import AppKit

/// Collection strip: works in any profile and can come up on its own with an app.
/// Size and position still belong to the profile, so the keys do not move.
struct DeckStrip: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var glyph = "star"
    var apps: [String] = [] // bundle ids
    var background = PanelBackground.aurora
    var media: String?
    var mediaName: String?
    var items: [DeckKey] = []

    /// Templates. Shortcuts checked in each app's documentation; where there is no reliable source, only meters.
    static var ready: [DeckStrip] {
        let cmd: UInt = 1 << 20, shift: UInt = 1 << 17, opt: UInt = 1 << 19, ctrl: UInt = 1 << 18
        func hot(_ t: String, _ code: UInt16, _ mods: UInt, _ label: String, _ glyph: String, _ color: String? = nil) -> DeckKey {
            DeckKey(title: t, icon: .glyph(glyph), color: color, action: .hotkey(code: code, mods: mods, label: label))
        }
        func k(_ a: DeckAction, _ t: String = "", _ color: String? = nil) -> DeckKey { DeckKey(title: t, color: color, action: a) }
        return [
            DeckStrip(name: L("Music"), glyph: "music", apps: ["com.spotify.client", "com.apple.Music"], background: .waves,
                      items: [k(.nowPlaying), k(.media(.previous)), k(.media(.playPause)), k(.media(.next)), k(.fader(.volume))]),
            DeckStrip(name: L("Browser"), glyph: "globe", apps: ["com.apple.Safari", "com.google.Chrome", "com.microsoft.edgemac"], background: .glow,
                      items: [hot(L("Previous tab"), 48, ctrl | shift, "⌃⇧⇥", "left"), hot(L("Next tab"), 48, ctrl, "⌃⇥", "right"), hot(L("New tab"), 17, cmd, "⌘T", "plus"),
                              hot(L("Reopen tab"), 17, cmd | shift, "⇧⌘T", "undo"), hot(L("Address"), 37, cmd, "⌘L", "search"), k(.fader(.volume))]),
            DeckStrip(name: "Slack", glyph: "hash", apps: ["com.tinyspeck.slackmacgap"],
                      items: [hot(L("Jump to"), 40, cmd, "⌘K", "search"), hot(L("Unread"), 0, cmd | shift, "⇧⌘A", "bell"), hot(L("Threads"), 17, cmd | shift, "⇧⌘T", "chat"),
                              hot(L("DMs"), 40, cmd | shift, "⇧⌘K", "users"), hot(L("Huddle mute"), 49, cmd | shift, "⇧⌘Space", "headphones", "#FF5A4F")]),
            DeckStrip(name: "Discord", glyph: "gamepad", apps: ["com.hnc.Discord"], background: .waves,
                      items: [hot(L("Mute"), 46, cmd | shift, "⇧⌘M", "micoff", "#FF5A4F"), hot(L("Deafen"), 2, cmd | shift, "⇧⌘D", "headphones", "#FF5A4F"), hot(L("Jump to"), 40, cmd, "⌘K", "search"),
                              k(.fader(.mic)), k(.fader(.volume))]),
            DeckStrip(name: L("Meeting (Zoom)"), glyph: "video", apps: ["us.zoom.xos"],
                      items: [hot(L("Microphone"), 0, cmd | shift, "⇧⌘A", "mic", "#4BA3FF"), hot(L("Camera"), 9, cmd | shift, "⇧⌘V", "video", "#4BA3FF"), hot(L("Raise hand"), 16, opt, "⌥Y", "hand", "#FFB03A"),
                              k(.timer(minutes: 30), L("Duration")), k(.fader(.volume))]),
            DeckStrip(name: L("Studio (OBS)"), glyph: "record", apps: ["com.obsproject.obs-studio"], background: .glow,
                      items: [k(.obs(.record), "", "#FF5A4F"), k(.obs(.micMute)), k(.monitor(.cpu)), k(.monitor(.gpu)), k(.disk(path: "/")), k(.fader(.mic))]),
            DeckStrip(name: "Xcode", glyph: "code", apps: ["com.apple.dt.Xcode"],
                      items: [hot(L("Run"), 15, cmd, "⌘R", "play", "#8BE04E"), hot(L("Stop"), 47, cmd, "⌘.", "cross", "#FF5A4F"), hot(L("Build"), 11, cmd, "⌘B", "bolt"), hot(L("Test"), 32, cmd, "⌘U", "check"),
                              k(.monitor(.cpu)), k(.monitor(.temperature))]),
            DeckStrip(name: L("Editing (Shotcut)"), glyph: "scissors", apps: ["com.Meltytech.Shotcut"],
                      items: [hot(L("Split"), 1, 0, "S", "scissors", "#FFB03A"), hot(L("Split all"), 1, shift, "⇧S", "layers"), hot(L("Ripple delete"), 7, 0, "X", "trash", "#FF5A4F"), hot(L("Undo"), 6, cmd, "⌘Z", "undo"),
                              k(.monitor(.cpu)), k(.disk(path: "/"))]),
            DeckStrip(name: "CapCut", glyph: "video", apps: ["com.lemon.lvoverseas"],
                      items: [hot(L("Undo"), 6, cmd, "⌘Z", "undo"), k(.monitor(.gpu)), k(.monitor(.memory)), k(.disk(path: "/")), k(.fader(.volume))]),
            DeckStrip(name: L("Presentation (Keynote)"), glyph: "tv", apps: ["com.apple.Keynote"], background: .glow,
                      items: [hot(L("Present"), 35, cmd | opt, "⌥⌘P", "play", "#8BE04E"), hot(L("Back"), 123, 0, "←", "left"), hot(L("Forward"), 124, 0, "→", "right"), hot(L("Black screen"), 11, 0, "B", "moon"),
                              k(.timer(minutes: 20), L("Time")), k(.clock)]),
            DeckStrip(name: L("3D and CAD"), glyph: "layers", apps: ["com.autodesk.dls.streamer.scriptapp.Autodesk-Fusion", "com.autodesk.fusion360", "org.blenderfoundation.blender", "com.bambulab.bambu-studio", "org.freecad.FreeCAD"], background: .glow,
                      items: [hot(L("Undo"), 6, cmd, "⌘Z", "undo"), k(.monitor(.gpu)), k(.monitor(.cpu)), k(.monitor(.memory)), k(.monitor(.temperature))]),
            DeckStrip(name: L("System"), glyph: "cpu", background: .glow,
                      items: [k(.monitor(.cpu)), k(.monitor(.gpu)), k(.monitor(.memory)), k(.monitor(.temperature)), k(.disk(path: "/")), k(.monitor(.battery))]),
            DeckStrip(name: L("Focus"), glyph: "coffee",
                      items: [k(.timer(minutes: 25), L("Focus")), k(.timer(minutes: 5), L("Break")), k(.counter, L("Rounds")), k(.clock)]),
            DeckStrip(name: L("Sound"), glyph: "sliders", background: .waves,
                      items: [k(.fader(.volume)), k(.media(.mute)), k(.fader(.mic)), k(.system(.micMute))]),
        ]
    }
}

/// Song playing in Spotify or Music. Both announce changes, so there is no polling.
final class NowPlaying {
    static let shared = NowPlaying()
    var onChange: () -> Void = {}
    /// Only queries the app (and asks for macOS permission) when the info is on screen.
    var wanted: () -> Bool = { false }
    var saveArt: (NSImage) -> String? = { _ in nil }

    private(set) var track = "", artist = "", art: String?, playing = false
    private var position = 0.0, duration = 0.0, at = Date.now, app = "", asking = false, artURL = ""

    static let apps = ["com.spotify.client", "com.apple.Music"]
    private func running(_ id: String) -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty }
    var available: Bool { !track.isEmpty && running(app) }
    var level: Double? {
        guard duration > 0 else { return nil }
        return min(1, max(0, (position + (playing ? Date.now.timeIntervalSince(at) : 0)) / duration))
    }

    func start() {
        for (name, id) in [("com.spotify.client.PlaybackStateChanged", Self.apps[0]), ("com.apple.Music.playerInfo", Self.apps[1])] {
            DistributedNotificationCenter.default().addObserver(forName: .init(name), object: nil, queue: .main) { n in
                let i = n.userInfo ?? [:]
                let name = i["Name"] as? String, artist = i["Artist"] as? String, state = i["Player State"] as? String
                let length = (i["Duration"] as? Double ?? i["Total Time"] as? Double ?? 0) / 1000, pos = i["Playback Position"] as? Double
                MainActor.assumeIsolated {
                    if state == "Stopped" { if self.app == id { self.track = "" } }
                    else if let name { self.set(id, name, artist ?? "", state == "Playing", pos ?? (name == self.track ? self.now : 0), length) }
                    self.onChange()
                    self.refresh()
                }
            }
        }
    }

    private var now: Double { position + (playing ? Date.now.timeIntervalSince(at) : 0) }
    private func set(_ id: String, _ t: String, _ a: String, _ on: Bool, _ pos: Double, _ length: Double) {
        if t != track || id != app { art = nil; artURL = "" }
        (app, track, artist, playing, position, duration, at) = (id, t, a, on, pos, length, .now)
    }

    func refresh() {
        guard !asking, wanted(), let id = Self.apps.first(where: running) else { return }
        asking = true
        let spotify = id == Self.apps[0]
        let script = """
        tell application id "\(id)"
        if player state is stopped then return ""
        set t to current track
        return (player state as text) & linefeed & (player position as text) & linefeed & (duration of t as text) & linefeed & \(spotify ? "artwork url of t" : "\"\"") & linefeed & artist of t & linefeed & name of t
        end tell
        """
        Task {
            defer { asking = false }
            guard let out = try? await ActionRunner.process("/usr/bin/osascript", ["-e", script], capture: true), let r = Self.parse(out, milliseconds: spotify) else { return }
            set(id, r.track, r.artist, r.playing, r.position, r.duration)
            onChange()
            await loadArt(r.art, for: r.track)
        }
    }

    static func parse(_ s: String, milliseconds: Bool) -> (playing: Bool, position: Double, duration: Double, art: String, artist: String, track: String)? {
        let l = s.split(separator: "\n", maxSplits: 5, omittingEmptySubsequences: false).map(String.init)
        guard l.count == 6, !l[5].isEmpty else { return nil }
        func n(_ v: String) -> Double { Double(v.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        return (l[0] == "playing", n(l[1]), n(l[2]) / (milliseconds ? 1000 : 1), l[3], l[4], l[5])
    }

    /// Album cover, only from Spotify's own servers.
    static func trusted(_ u: URL) -> Bool {
        guard u.scheme == "https", let h = u.host() else { return false }
        return ["scdn.co", "spotifycdn.com"].contains { h == $0 || h.hasSuffix("." + $0) }
    }

    private func loadArt(_ s: String, for t: String) async {
        guard s != artURL, let u = URL(string: s), Self.trusted(u) else { return }
        artURL = s
        guard let (d, _) = try? await URLSession.shared.data(for: URLRequest(url: u, timeoutInterval: 8)), d.count < 5_000_000, let img = NSImage(data: d), t == track else { return }
        art = saveArt(img)
        onChange()
    }
}
