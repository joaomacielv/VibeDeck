import Foundation

// MARK: - Actions

enum MediaCommand: String, Codable, CaseIterable {
    case playPause, next, previous, volumeUp, volumeDown, mute, brightnessUp, brightnessDown
}

enum SystemCommand: String, Codable, CaseIterable {
    case micMute, lockScreen, sleepDisplay, screenshot, missionControl, showDesktop, darkMode, emojiPanel
}

enum MonitorKind: String, Codable, CaseIterable {
    case cpu, memory, battery, gpu, temperature
    var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: L("Memory")
        case .battery: L("Battery")
        case .gpu: "GPU"
        case .temperature: L("Temperature")
        }
    }
    var glyph: String { self == .gpu ? "monitor" : self == .temperature ? "thermometer" : rawValue }
}
enum FaderTarget: String, Codable, CaseIterable { case volume, mic }

struct ActionStep: Codable, Equatable, Identifiable {
    var id = UUID()
    var action: DeckAction
    var delay: Double = 0.3
}

indirect enum DeckAction: Codable, Equatable {
    case none
    case hotkey(code: UInt16, mods: UInt, label: String)
    case openApp(path: String)
    case openURL(String)
    case openPath(String)
    case typeText(String)
    case media(MediaCommand)
    case system(SystemCommand)
    case shell(String)
    case shortcut(String)
    case multi([ActionStep])
    case toggle(DeckAction, DeckAction)
    case sound(path: String)
    case request(method: String, url: String)
    case obs(OBSCommand)
    case obsScene(name: String, index: Int)
    case folder(UUID)
    case back
    case nextPage
    case previousPage
    case profile(UUID)
    case timer(minutes: Int)
    case counter
    case clock
    case monitor(MonitorKind)
    case disk(path: String) // mount point; "/" is the Mac's own disk
    case fader(FaderTarget)
    case nowPlaying
}

extension DeckAction {
    var defaultTitle: String {
        switch self {
        case .none: L("Empty")
        case .hotkey(_, _, let label): label.isEmpty ? L("Shortcut") : label
        case .openApp(let p): p.isEmpty ? L("Open app") : FileManager.default.displayName(atPath: p).replacingOccurrences(of: ".app", with: "")
        case .openURL(let u): URL(string: u)?.host()?.replacingOccurrences(of: "www.", with: "") ?? L("Website")
        case .openPath(let p): p.isEmpty ? L("File") : (p as NSString).lastPathComponent
        case .typeText: L("Text")
        case .media(let m):
            switch m {
            case .playPause: L("Play")
            case .next: L("Next")
            case .previous: L("Previous")
            case .volumeUp: L("Volume +")
            case .volumeDown: L("Volume −")
            case .mute: L("Mute")
            case .brightnessUp: L("Brightness +")
            case .brightnessDown: L("Brightness −")
            }
        case .system(let s):
            switch s {
            case .micMute: L("Microphone")
            case .lockScreen: L("Lock")
            case .sleepDisplay: L("Screen off")
            case .screenshot: L("Capture")
            case .missionControl: L("Windows")
            case .showDesktop: L("Desktop")
            case .darkMode: L("Light/dark")
            case .emojiPanel: L("Emoji")
            }
        case .shell: L("Command")
        case .shortcut(let n): n.isEmpty ? L("Mac shortcut") : n
        case .multi: L("Sequence")
        case .toggle: L("Toggle")
        case .sound(let p): p.isEmpty ? L("Sound") : ((p as NSString).lastPathComponent as NSString).deletingPathExtension
        case .request: L("Request")
        case .obs(let c): c.title
        case .obsScene(let n, let i): n.isEmpty ? L("Scene {0}", i + 1) : n
        case .folder: L("Folder")
        case .back: L("Back")
        case .nextPage: L("Forward")
        case .previousPage: L("Backward")
        case .profile: L("Profile")
        case .timer(let m): L("{0} min", m)
        case .counter: L("Counter")
        case .clock: L("Clock")
        case .monitor(let k): k.title
        case .disk(let p): p == "/" ? L("Disk") : (p as NSString).lastPathComponent
        case .fader(let t): t == .volume ? L("Volume") : L("Mic gain")
        case .nowPlaying: L("Now playing")
        }
    }

    var glyph: String {
        switch self {
        case .none: "plus"
        case .hotkey: "keyboard"
        case .openApp: "grid"
        case .openURL: "globe"
        case .openPath: "file"
        case .typeText: "text"
        case .media(let m):
            switch m {
            case .playPause: "playpause"
            case .next: "next"
            case .previous: "previous"
            case .volumeUp: "volume"
            case .volumeDown: "volumelow"
            case .mute: "volumeoff"
            case .brightnessUp: "sun"
            case .brightnessDown: "sunlow"
            }
        case .system(let s):
            switch s {
            case .micMute: "mic"
            case .lockScreen: "lock"
            case .sleepDisplay: "moon"
            case .screenshot: "crop"
            case .missionControl: "windows"
            case .showDesktop: "monitor"
            case .darkMode: "contrast"
            case .emojiPanel: "smile"
            }
        case .shell: "terminal"
        case .shortcut: "bolt"
        case .multi: "steps"
        case .toggle: "toggle"
        case .sound: "music"
        case .request: "cloud"
        case .obs(let c): c.glyph
        case .obsScene: "layers"
        case .folder: "folder"
        case .back: "back"
        case .nextPage: "right"
        case .previousPage: "left"
        case .profile: "layers"
        case .timer: "timer"
        case .counter: "hash"
        case .clock: "clock"
        case .monitor(let k): k.glyph
        case .disk: "disk"
        case .fader(let t): t == .volume ? "volume" : "mic"
        case .nowPlaying: "music"
        }
    }

    /// How the key behaves on the phone.
    var kind: String {
        switch self {
        case .fader: "fader"
        case .nowPlaying: "track"
        case .clock, .monitor, .disk, .timer, .counter: "live"
        default: "button"
        }
    }

    /// With the Mac locked, the phone only touches sound and things inside the deck.
    var allowedWhileLocked: Bool {
        switch self {
        case .media, .nowPlaying, .fader, .system(.micMute), .timer, .counter, .clock, .monitor, .disk, .folder, .back, .nextPage, .previousPage, .profile, .none: true
        default: false
        }
    }

    /// Sends keystrokes to other apps, which macOS only allows with Accessibility.
    var needsAccessibility: Bool {
        switch self {
        case .hotkey, .typeText: true
        case .media(let m): ![.volumeUp, .volumeDown, .mute].contains(m)
        case .system(let s): [.lockScreen, .screenshot, .emojiPanel].contains(s)
        case .multi(let steps): steps.contains { $0.action.needsAccessibility }
        case .toggle(let a, let b): a.needsAccessibility || b.needsAccessibility
        default: false
        }
    }
}

// MARK: - Deck

enum KeyIcon: Codable, Equatable {
    case auto
    case glyph(String)
    case emoji(String)
    case image(String) // hash of the PNG in the images folder
}

struct DeckKey: Codable, Equatable, Identifiable {
    var id = UUID()
    var title = ""
    var showTitle = true
    var icon: KeyIcon = .auto
    var color: String?
    var action: DeckAction
    var hold: DeckAction?
    var double: DeckAction?

    var displayTitle: String { title.isEmpty ? action.defaultTitle : title }
}

struct DeckPage: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = ""
    var isFolder = false
    var keys: [Int: DeckKey] = [:]
}

struct DeckProfile: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var vibe = "ember"
    var rows = 3
    var cols = 5
    var pages: [DeckPage] = [DeckPage()]
    var linkedApps: [String] = [] // bundle ids
    var panel: DeckPanel? // digital strip

    var activePanel: DeckPanel? { panel?.on == true ? panel : nil }
    var allKeys: [DeckKey] { pages.flatMap { $0.keys.values } + (activePanel?.items ?? []) }

    var mainPages: [DeckPage] { pages.filter { !$0.isFolder } }
    func page(_ id: UUID) -> DeckPage? { pages.first { $0.id == id } }
}

enum KeyShape: String, Codable, CaseIterable {
    case square, wide, fill
    var name: String { self == .square ? L("Square") : self == .wide ? L("Wide") : L("Full screen") }
}

/// Same math as DeckScreen.kt, so the editor shows what the phone shows.
struct DeckLayout {
    static let footer = 0.09 // footer of the phone in landscape, as a fraction of the height
    static func footer(_ p: Posture) -> Double { p == .port ? 0.045 : footer }
    let w: Double, h: Double, gap: Double, left: Double, top: Double

    init(width: Double, height: Double, rows: Int, cols: Int, shape: KeyShape) {
        let r = Double(rows), c = Double(cols), g = 0.13
        let byW = width / (c + (c - 1) * g + 0.5), byH = height / (r + (r - 1) * g + 0.36)
        switch shape {
        case .square: w = min(byW, byH); h = w; gap = w * g
        case .wide: h = min(byH, byW * 1.25); w = min(byW, h * 1.4); gap = min(w, h) * g
        case .fill:
            gap = min(width / c, height / r) * 0.1
            w = (width - gap * (c + 1)) / c
            h = (height - gap * (r + 1)) / r
        }
        left = (width - w * c - gap * (c - 1)) / 2
        top = (height - h * r - gap * (r - 1)) / 2
    }
    /// How many columns of square keys fill the screen best.
    static func bestCols(rows: Int, ratio: Double) -> Int {
        let cell = (1 - footer) / (Double(rows) + Double(rows - 1) * 0.13 + 0.36)
        return min(10, max(1, Int(((ratio / cell - 0.5 + 0.13) / 1.13).rounded(.down))))
    }
}

extension DeckProfile {
    private static func hot(_ title: String, _ code: UInt16, _ mods: UInt, _ label: String, _ glyph: String, _ color: String? = nil) -> DeckKey {
        DeckKey(title: title, icon: .glyph(glyph), color: color, action: .hotkey(code: code, mods: mods, label: label))
    }

    /// Default Zoom shortcuts for macOS.
    static var zoom: DeckProfile {
        let cmd: UInt = 1 << 20, shift: UInt = 1 << 17, opt: UInt = 1 << 19
        let page = DeckPage(name: L("Meeting"), keys: [
            0: hot(L("Microphone"), 0, cmd | shift, "⇧⌘A", "mic", "#4BA3FF"),
            1: hot(L("Camera"), 9, cmd | shift, "⇧⌘V", "video", "#4BA3FF"),
            2: hot(L("Share"), 1, cmd | shift, "⇧⌘S", "upload", "#8BE04E"),
            3: hot(L("Raise hand"), 16, opt, "⌥Y", "hand", "#FFB03A"),
            4: DeckKey(action: .fader(.volume)),
            5: hot(L("Chat"), 4, cmd | shift, "⇧⌘H", "chat"),
            6: hot(L("Participants"), 32, cmd, "⌘U", "users"),
            7: hot(L("Gallery"), 13, cmd | shift, "⇧⌘W", "grid"),
            8: hot(L("Full screen"), 3, cmd | shift, "⇧⌘F", "monitor"),
            9: DeckKey(action: .clock),
            10: DeckKey(title: L("Mac mute"), action: .system(.micMute)),
            11: hot(L("Record"), 15, cmd | shift, "⇧⌘R", "record"),
            12: DeckKey(title: L("Duration"), action: .timer(minutes: 30)),
            13: DeckKey(action: .fader(.mic)),
            14: hot(L("Leave"), 13, cmd, "⌘W", "cross", "#FF5A4F"),
        ])
        return DeckProfile(name: "Zoom", vibe: "mist", pages: [page], linkedApps: ["us.zoom.xos"])
    }

    /// Uses the direct connection to OBS: needs neither shortcuts nor Accessibility.
    static var obs: DeckProfile {
        var keys: [Int: DeckKey] = [
            0: DeckKey(color: "#FF5A4F", action: .obs(.record)),
            1: DeckKey(title: L("Pause"), action: .obs(.pauseRecord)),
            2: DeckKey(color: "#C77DFF", action: .obs(.stream)),
            3: DeckKey(title: L("Microphone"), action: .obs(.micMute)),
            4: DeckKey(action: .fader(.mic)),
            10: DeckKey(title: L("Virtual cam"), action: .obs(.virtualCamera)),
            11: DeckKey(title: L("Replay"), action: .obs(.saveReplay)),
            12: DeckKey(action: .clock),
            13: DeckKey(action: .monitor(.cpu)),
            14: DeckKey(title: L("Mac sound"), action: .fader(.volume)),
        ]
        for i in 0..<5 { keys[5 + i] = DeckKey(color: "#FFB03A", action: .obsScene(name: "", index: i)) }
        return DeckProfile(name: "OBS", vibe: "vinyl", pages: [DeckPage(name: L("Studio"), keys: keys)], linkedApps: ["com.obsproject.obs-studio"])
    }
}

struct DeckLibrary: Codable, Equatable {
    func light(_ k: DeckKey, slot: Int, in p: DeckProfile) -> String {
        let auto = Vibe.named(p.vibe).light(slot: slot, cols: p.cols)
        return syncLights == true ? auto : k.color ?? auto
    }

    var orientation: Posture?
    /// With no choice made, the old rule applies: a grid taller than it is wide means a portrait phone.
    func posture(_ p: DeckProfile) -> Posture { orientation ?? (p.cols < p.rows ? .port : .land) }

    /// Rotates a profile's grid. The reading order of the keys does not change, so nothing is lost and it can be undone.
    static func turn(_ p: inout DeckProfile) {
        (p.rows, p.cols) = (p.cols, p.rows)
        if let s = p.panel?.side, !s.isRow { p.panel?.side = s == .left ? .top : .bottom }
    }

    mutating func setOrientation(_ o: Posture) {
        for i in profiles.indices where (o == .port) != (profiles[i].cols < profiles[i].rows) && profiles[i].cols != profiles[i].rows { Self.turn(&profiles[i]) }
        orientation = o
    }

    var strips: [DeckStrip]?   // strip collection
    var autoStrips: Bool?      // nil or true: the strip follows the app in use
    func strip(_ id: UUID?) -> DeckStrip? { strips?.first { $0.id == id } }

    /// Changes what the strip shows: size and position stay in the profile, content goes to the collection strip (or to the profile).
    mutating func updatePanel(profile: UUID, strip: UUID?, _ change: (inout DeckPanel) -> Void) {
        guard let i = profiles.firstIndex(where: { $0.id == profile }), let own = profiles[i].panel else { return }
        let n = strips?.firstIndex { $0.id == strip }
        var p = own.showing(n.map { strips![$0] })
        change(&p)
        guard let n else { profiles[i].panel = p; return }
        (profiles[i].panel!.on, profiles[i].panel!.side, profiles[i].panel!.share) = (p.on, p.side, p.share)
        (strips![n].items, strips![n].background, strips![n].media, strips![n].mediaName) = (p.items, p.background, p.media, p.mediaName)
    }

    var profiles: [DeckProfile]
    var restMinutes = 5
    var haptics = true
    var fillIcons: Bool?
    var plainMeters: Bool? // meters without the live graph
    var syncLights: Bool? // ignores the keys' own colors without erasing them
    var shape: KeyShape? // optional: older files do not have this field

    static var starter: DeckLibrary {
        func k(_ a: DeckAction, _ t: String = "", hold: DeckAction? = nil) -> DeckKey { DeckKey(title: t, action: a, hold: hold) }
        let apps = DeckPage(name: L(L("Apps")), isFolder: true, keys: [
            0: k(.back),
            1: k(.openApp(path: "/System/Applications/Notes.app")),
            2: k(.openApp(path: "/System/Applications/Calendar.app")),
            3: k(.openApp(path: "/System/Applications/Mail.app")),
            4: k(.openApp(path: "/System/Applications/Music.app")),
            5: k(.openApp(path: "/System/Applications/Calculator.app")),
            6: k(.openApp(path: "/System/Applications/System Settings.app")),
        ])
        let main = DeckPage(name: L("Home"), keys: [
            0: k(.system(.micMute)),
            1: k(.media(.previous)),
            2: k(.media(.playPause)),
            3: k(.media(.next)),
            4: k(.fader(.volume)),
            5: k(.openApp(path: "/Applications/Safari.app")),
            6: k(.folder(apps.id), L("Apps")),
            7: k(.system(.screenshot)),
            8: k(.system(.missionControl)),
            9: k(.system(.darkMode)),
            10: k(.clock),
            11: k(.timer(minutes: 25), L("Focus")),
            12: k(.monitor(.cpu)),
            13: k(.system(.emojiPanel)),
            14: k(.system(.lockScreen)),
        ])
        return DeckLibrary(profiles: [DeckProfile(name: L("Everyday"), pages: [main, apps])])
    }
}

// MARK: - Vibes

struct Vibe: Identifiable {
    let id: String
    let name: String
    let base: String      // deck background
    let horizon: String   // glow rising from the bottom
    let keys: [String]    // key lights

    func light(slot: Int, cols: Int) -> String {
        // Diagonal: neighbors never repeat the same light.
        keys[(slot % max(cols, 1) + slot / max(cols, 1)) % keys.count]
    }

    static let all: [Vibe] = [
        Vibe(id: "ember", name: "Ember", base: "#160D0B", horizon: "#5A1E12", keys: ["#FF6A3D", "#FFB03A", "#FF4F6D", "#FFD9A0"]),
        Vibe(id: "tide", name: "Tide", base: "#06141A", horizon: "#0B4650", keys: ["#2FD6C3", "#4BA3FF", "#B8F26B", "#8FE3FF"]),
        Vibe(id: "berry", name: "Berry", base: "#170A16", horizon: "#541545", keys: ["#FF4FA3", "#C77DFF", "#FF8A5C", "#FFC2E2"]),
        Vibe(id: "forest", name: "Forest", base: "#0B130C", horizon: "#24451F", keys: ["#8BE04E", "#F2D544", "#3FC98A", "#DDEFA8"]),
        Vibe(id: "mist", name: "Mist", base: "#12161C", horizon: "#36465A", keys: ["#A9C4E4", "#E8D3C0", "#B9D8CB", "#D6C8EA"]),
        Vibe(id: "vinyl", name: "Vinyl", base: "#0C0C0C", horizon: "#2A2A2A", keys: ["#F2F0EA", "#F2F0EA", "#E5383B", "#F2F0EA"]),
    ]
    static func named(_ id: String) -> Vibe { all.first { $0.id == id } ?? all[0] }
}
