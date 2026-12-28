import AppKit
import ApplicationServices

struct ActionError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

/// Runs on the Mac. Navigation (folders, pages, profiles) is handled by DeckStore.
enum ActionRunner {
    static var accessibilityGranted: Bool { AXIsProcessTrusted() }
    static var screenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }
    static func askAccessibility() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static func run(_ action: DeckAction) async throws {
        switch action {
        case .multi, .toggle: break // each step is checked when its turn comes
        case .media(let m) where !accessibilityGranted && playerScript(m) != nil:
            try await process("/usr/bin/osascript", ["-e", playerScript(m)!])
            return
        default: break
        }
        var composite = false
        if case .multi = action { composite = true }
        if action.needsAccessibility, !composite, !accessibilityGranted {
            throw ActionError(L("Allow Accessibility on your Mac"))
        }
        switch action {
        case .hotkey(let code, let mods, let label):
            guard !label.isEmpty else { throw ActionError(L("No shortcut set")) }
            press(code, CGEventFlags(rawValue: UInt64(mods)))
        case .openApp(let path):
            guard FileManager.default.fileExists(atPath: path) else { throw ActionError(L("App not found")) }
            _ = try await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init())
        case .openURL(let s):
            guard let u = normalizedURL(s), NSWorkspace.shared.open(u) else { throw ActionError(L("Invalid address")) }
        case .openPath(let p):
            guard FileManager.default.fileExists(atPath: p), NSWorkspace.shared.open(URL(fileURLWithPath: p)) else { throw ActionError(L("File not found")) }
        case .typeText(let s): try await type(s)
        case .media(let m): try media(m)
        case .system(let s): try await system(s)
        case .shell(let cmd):
            guard !cmd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ActionError(L("The command is empty")) }
            try await process("/bin/zsh", ["-lc", cmd])
        case .shortcut(let name):
            guard !name.isEmpty else { throw ActionError(L("Choose a shortcut")) }
            try await process("/usr/bin/shortcuts", ["run", name])
        case .multi(let steps):
            for (i, s) in steps.enumerated() {
                try await run(s.action)
                if i < steps.count - 1 { try await Task.sleep(for: .seconds(max(0, s.delay))) }
            }
        case .obs(let c): try await OBSClient.shared.run(c)
        case .obsScene(let n, let i): try await OBSClient.shared.show(name: n, index: i)
        case .request(let method, let s):
            guard let u = normalizedURL(s), u.scheme == "http" || u.scheme == "https" else { throw ActionError(L("Invalid address")) }
            var r = URLRequest(url: u, timeoutInterval: 10)
            r.httpMethod = method
            let (_, resp) = try await URLSession.shared.data(for: r)
            if let code = (resp as? HTTPURLResponse)?.statusCode, code >= 400 { throw ActionError(L("The site returned error {0}", code)) }
        case .nowPlaying: try await run(.media(.playPause))
        case .none: throw ActionError(L("This key has no action"))
        case .toggle, .sound, .folder, .back, .nextPage, .previousPage, .profile, .timer, .counter, .clock, .monitor, .disk, .fader: break
        }
    }

    /// Without Accessibility, it can still talk directly to Spotify or Music when they are open.
    private static func playerScript(_ m: MediaCommand) -> String? {
        let verb: String
        switch m {
        case .playPause: verb = "playpause"
        case .next: verb = "next track"
        case .previous: verb = "previous track"
        default: return nil
        }
        let app = ["com.spotify.client", "com.apple.Music"].first { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
        return app.map { "tell application id \"\($0)\" to \(verb)" }
    }

    static func normalizedURL(_ s: String) -> URL? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        // "localhost:3000" has a colon but it is not a scheme.
        let hasScheme = t.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*:(?![0-9])", options: .regularExpression) != nil
        let local = t.hasPrefix("localhost") || t.hasPrefix("127.0.0.1")
        return URL(string: hasScheme ? t : (local ? "http://" : "https://") + t)
    }

    static func setFader(_ t: FaderTarget, _ v: Double) throws {
        guard Audio.setLevel(Float(v), input: t == .mic) else {
            throw ActionError(t == .mic ? L("This microphone has no adjustable gain") : L("This output has no adjustable volume"))
        }
    }

    // MARK: Keyboard

    private static func press(_ code: UInt16, _ flags: CGEventFlags) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
        }
    }

    private static func type(_ s: String) async throws {
        for ch in s {
            if ch == "\n" { press(36, []) } else {
                let units = Array(String(ch).utf16)
                for down in [true, false] {
                    let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                    e?.flags = []
                    e?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                    e?.post(tap: .cghidEventTap)
                }
            }
            try await Task.sleep(for: .milliseconds(4))
        }
    }

    private static func mediaKey(_ key: Int32) {
        for down in [true, false] {
            let state = down ? 0xA : 0xB
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                               timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                               data1: Int(key) << 16 | state << 8, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    private static func media(_ m: MediaCommand) throws {
        func step(_ d: Float) throws {
            guard let v = Audio.level(input: false), Audio.setLevel(v + d, input: false) else { throw ActionError(L("This output has no adjustable volume")) }
        }
        switch m {
        case .playPause: mediaKey(NX_KEYTYPE_PLAY)
        case .next: mediaKey(NX_KEYTYPE_NEXT)
        case .previous: mediaKey(NX_KEYTYPE_PREVIOUS)
        case .brightnessUp: mediaKey(NX_KEYTYPE_BRIGHTNESS_UP)
        case .brightnessDown: mediaKey(NX_KEYTYPE_BRIGHTNESS_DOWN)
        case .volumeUp: try step(0.0625)
        case .volumeDown: try step(-0.0625)
        case .mute:
            guard Audio.setMuted(!Audio.muted(input: false), input: false) else { throw ActionError(L("This output can’t be muted")) }
        }
    }

    private static func system(_ s: SystemCommand) async throws {
        let mc = "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control"
        switch s {
        case .micMute:
            guard Audio.setMuted(!Audio.muted(input: true), input: true) else { throw ActionError(L("This microphone can’t be muted")) }
        case .lockScreen: press(12, [.maskCommand, .maskControl])
        case .screenshot: press(23, [.maskCommand, .maskShift])
        case .emojiPanel: press(49, [.maskCommand, .maskControl])
        case .sleepDisplay: try await process("/usr/bin/pmset", ["displaysleepnow"])
        case .missionControl: try await process(mc, [])
        case .showDesktop: try await process(mc, ["1"])
        case .darkMode:
            try await process("/usr/bin/osascript", ["-e", "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"])
        }
    }

    // MARK: Processes

    /// Waits up to 8 s for the result; after that the command keeps running and the key is reported as ok.
    @discardableResult
    static func process(_ path: String, _ args: [String], capture: Bool = false) async throws -> String {
        let log = FileManager.default.temporaryDirectory.appending(path: "vibedeck-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600])
        defer { try? FileManager.default.removeItem(at: log) }
        let out = try FileHandle(forWritingTo: log)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = capture ? out : FileHandle.nullDevice
        p.standardError = capture ? FileHandle.nullDevice : out
        try p.run()
        for _ in 0..<160 where p.isRunning { try await Task.sleep(for: .milliseconds(50)) }
        guard !p.isRunning else { return "" }
        let text = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard p.terminationStatus == 0 else {
            throw ActionError(text.isEmpty ? L("Failed (code {0})", p.terminationStatus) : String(text.suffix(90)))
        }
        return text
    }

    static func shortcutNames() async -> [String] {
        ((try? await process("/usr/bin/shortcuts", ["list"], capture: true)) ?? "").split(separator: "\n").map(String.init).sorted()
    }
}
