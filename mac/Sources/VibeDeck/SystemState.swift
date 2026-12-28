import AppKit
import CoreAudio
import IOKit.ps

enum Audio {
    private static func device(input: Bool) -> AudioDeviceID? {
        var a = AudioObjectPropertyAddress(mSelector: input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }

    private static func addresses(_ sel: AudioObjectPropertySelector, input: Bool) -> [AudioObjectPropertyAddress] {
        // Some devices only expose volume per channel (1 and 2), without the main channel.
        [0, 1, 2].map { AudioObjectPropertyAddress(mSelector: sel, mScope: input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput, mElement: $0) }
    }

    private static func get<T>(_ sel: AudioObjectPropertySelector, input: Bool, _ zero: T) -> T? {
        guard let dev = device(input: input) else { return nil }
        for var a in addresses(sel, input: input) where AudioObjectHasProperty(dev, &a) {
            var v = zero
            var size = UInt32(MemoryLayout<T>.size)
            if AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &v) == noErr { return v }
        }
        return nil
    }

    private static func set<T>(_ sel: AudioObjectPropertySelector, input: Bool, _ value: T) -> Bool {
        guard let dev = device(input: input) else { return false }
        var ok = false
        for var a in addresses(sel, input: input) where AudioObjectHasProperty(dev, &a) {
            var settable: DarwinBoolean = false
            guard AudioObjectIsPropertySettable(dev, &a, &settable) == noErr, settable.boolValue else { continue }
            var v = value
            if AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<T>.size), &v) == noErr {
                ok = true
                if a.mElement == 0 { break }
            }
        }
        return ok
    }

    static func level(input: Bool) -> Float? { get(kAudioDevicePropertyVolumeScalar, input: input, Float32(0)) }
    static func setLevel(_ v: Float, input: Bool) -> Bool {
        if !input, v > 0, muted(input: false) { _ = setMuted(false, input: false) }
        return set(kAudioDevicePropertyVolumeScalar, input: input, Float32(min(1, max(0, v))))
    }

    private static var micBeforeMute: Float?
    static func muted(input: Bool) -> Bool {
        if let m = get(kAudioDevicePropertyMute, input: input, UInt32(0)), m != 0 { return true }
        return input && micBeforeMute != nil && (level(input: true) ?? 1) == 0
    }
    static func setMuted(_ on: Bool, input: Bool) -> Bool {
        if set(kAudioDevicePropertyMute, input: input, UInt32(on ? 1 : 0)) { return true }
        guard input else { return false }
        // Microphone without a mute control: sets the gain to zero and remembers the previous value.
        if on {
            let before = level(input: true)
            guard setLevel(0, input: true) else { return false }
            micBeforeMute = before
            return true
        }
        let ok = setLevel(micBeforeMute ?? 0.7, input: true)
        if ok { micBeforeMute = nil }
        return ok
    }
}

enum Vitals {
    private static var last: (busy: Double, total: Double)?
    private static var cpuValue = 0.0

    /// Called once per second.
    static func sample() {
        var info = host_cpu_load_info()
        var n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &n) }
        }
        guard r == KERN_SUCCESS else { return }
        let t = info.cpu_ticks
        let busy = Double(t.0) + Double(t.1) + Double(t.3), total = busy + Double(t.2)
        if let l = last, total > l.total { cpuValue = cpuValue * 0.5 + (busy - l.busy) / (total - l.total) * 0.5 }
        last = (busy, total)
    }

    static var cpu: Double { cpuValue }

    /// Each hardware query is expensive and several keys ask for the same value: one reading serves them all.
    private struct Cached<T> {
        let every: Double
        var at = Date.distantPast, value: T?
        mutating func get(_ read: () -> T) -> T {
            if let value, abs(at.timeIntervalSinceNow) < every { return value }
            let v = read()
            (at, value) = (.now, v)
            return v
        }
    }
    private static var memoryCache = Cached<Double>(every: 0.8)
    private static var gpuCache = Cached<(load: Double, memory: Double)?>(every: 0.8)
    private static var temperatureCache = Cached<Double?>(every: 2.8)
    private static var batteryCache = Cached<(level: Double, charging: Bool)?>(every: 2.8)
    static var memory: Double { memoryCache.get { readMemory() } }
    static var gpu: (load: Double, memory: Double)? { gpuCache.get { readGPU() } }
    static var temperature: Double? { temperatureCache.get { readTemperature() } }
    static var battery: (level: Double, charging: Bool)? { batteryCache.get { readBattery() } }

    private static func readMemory() -> Double {
        var s = vm_statistics64()
        var n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &s) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &n) }
        }
        guard r == KERN_SUCCESS else { return 0 }
        let used = Double(s.active_count) + Double(s.wire_count) + Double(s.compressor_page_count)
        return min(1, used * Double(sysconf(_SC_PAGESIZE)) / Double(ProcessInfo.processInfo.physicalMemory))
    }

    static var memoryUsed: Double { memory * Double(ProcessInfo.processInfo.physicalMemory) }

    /// Usage (0 to 1) and memory in bytes, like Activity Monitor.
    private static func readGPU() -> (load: Double, memory: Double)? {
        var it = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(it) }
        var best: (Double, Double)?
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            guard let d = IORegistryEntryCreateCFProperty(s, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
                  let u = d["Device Utilization %"] as? Double else { continue }
            if best == nil || u / 100 > best!.0 { best = (min(1, u / 100), d["In use system memory"] as? Double ?? 0) }
        }
        return best
    }

    /// Average of the chip's sensors, in °C. macOS has no public API for this, so each function is
    /// looked up at run time: if it disappears in a future version, the key just shows a dash.
    private static func readTemperature() -> Double? {
        let v = Sensors.shared?.read().filter { $0 > 0 && $0 < 130 } ?? []
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }

    private static func readBattery() -> (level: Double, charging: Bool)? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Double, let max = d[kIOPSMaxCapacityKey] as? Double, max > 0 else { continue }
            return (cur / max, d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return nil
    }

    /// Keeps the latest readings of each meter for the graph.
    static let points = 40
    private(set) static var history: [MonitorKind: [Double]] = [:]
    private static var batteryAt = Date.distantPast
    static func record(_ k: MonitorKind, _ v: Double) {
        history[k] = Array((history[k, default: []] + [min(1, max(0, v))]).suffix(points))
    }

    /// Called once per second, only with the meters that are in the deck.
    static func record(_ used: Set<MonitorKind>) {
        for k in used {
            switch k {
            case .cpu: record(k, cpu)
            case .memory: record(k, memory)
            case .gpu: record(k, gpu?.load ?? 0)
            case .temperature: record(k, ((temperature ?? 30) - 30) / 70)
            case .battery:
                // Battery charge changes slowly: one point per minute.
                guard Date.now.timeIntervalSince(batteryAt) >= 60 else { continue }
                batteryAt = .now
                record(k, battery?.level ?? 0)
            }
        }
    }

    static var darkMode: Bool { UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" }
}

private final class Sensors {
    static let shared = Sensors()
    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias Match = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias Services = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias Property = @convention(c) (AnyObject, CFString) -> Unmanaged<CFTypeRef>?
    private typealias Event = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias Value = @convention(c) (AnyObject, Int32) -> Double
    private let client: AnyObject, dies: [AnyObject], event: Event, value: Value

    private init?() {
        guard let h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW),
              let a = dlsym(h, "IOHIDEventSystemClientCreate"), let b = dlsym(h, "IOHIDEventSystemClientSetMatching"),
              let c = dlsym(h, "IOHIDEventSystemClientCopyServices"), let d = dlsym(h, "IOHIDServiceClientCopyProperty"),
              let e = dlsym(h, "IOHIDServiceClientCopyEvent"), let f = dlsym(h, "IOHIDEventGetFloatValue"),
              let cl = unsafeBitCast(a, to: Create.self)(nil)?.takeRetainedValue() else { return nil }
        _ = unsafeBitCast(b, to: Match.self)(cl, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        let all = unsafeBitCast(c, to: Services.self)(cl)?.takeRetainedValue() as? [AnyObject] ?? []
        let prop = unsafeBitCast(d, to: Property.self)
        client = cl
        dies = all.filter { (prop($0, "Product" as CFString)?.takeRetainedValue() as? String)?.contains("tdie") == true }
        event = unsafeBitCast(e, to: Event.self)
        value = unsafeBitCast(f, to: Value.self)
    }

    func read() -> [Double] { dies.compactMap { event($0, 15, 0, 0).map { value($0.takeRetainedValue(), 15 << 16) } } }
}

struct DiskInfo: Equatable, Identifiable, Sendable {
    let path: String, name: String, total: Double, free: Double
    nonisolated var id: String { path }
    nonisolated var used: Double { total > 0 ? min(1, max(0, 1 - free / total)) : 0 }

    /// Local disks visible in Finder. Off the main thread: a sleeping external disk takes a while to answer.
    nonisolated static func scan() -> [DiskInfo] {
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeIsLocalKey]
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []).compactMap { u in
            guard let v = try? u.resourceValues(forKeys: keys), v.volumeIsLocal == true, let total = v.volumeTotalCapacity, total > 0 else { return nil }
            // Finder counts as free what macOS can purge on its own; outside the Mac's own disk that value comes back as zero.
            let important = Double(v.volumeAvailableCapacityForImportantUsage ?? 0)
            return DiskInfo(path: u.path, name: v.volumeName ?? u.lastPathComponent, total: Double(total), free: important > 0 ? important : Double(v.volumeAvailableCapacity ?? 0))
        }
    }

    /// Same math as Finder: 1 GB = 1 billion bytes.
    static func size(_ b: Double) -> String {
        func n(_ v: Double) -> String { v < 10 ? String(format: "%.1f", v).replacingOccurrences(of: ".", with: AppLanguage.locale.decimalSeparator ?? ".") : "\(Int(v.rounded()))" }
        return b >= 999.5e9 ? n(b / 1e12) + " TB" : n(b / 1e9) + " GB"
    }
}
