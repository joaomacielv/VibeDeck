import SwiftUI

struct CatalogItem: Identifiable {
    let name: String
    let hint: String
    let action: DeckAction
    var id: String { name }
}

enum Catalog {
    static var groups: [(name: String, items: [CatalogItem])] { [
        (L("Essentials"), [
            .init(name: L("Open app"), hint: L("Opens it or brings it to the front"), action: .openApp(path: "")),
            .init(name: L("Keyboard shortcut"), hint: L("Presses a combination, like ⌘C"), action: .hotkey(code: 0, mods: 0, label: "")),
            .init(name: L("Open website"), hint: L("In your default browser"), action: .openURL("")),
            .init(name: L("File or folder"), hint: L("Opens in Finder or the right app"), action: .openPath("")),
            .init(name: L("Type text"), hint: L("Types for you in any app"), action: .typeText("")),
        ]),
        (L("Sound and media"), [
            .init(name: L("Now playing"), hint: L("Track, artist and artwork"), action: .nowPlaying),
            .init(name: L("Play and pause"), hint: L("Controls whatever is playing"), action: .media(.playPause)),
            .init(name: L("Next track"), hint: L("Skips the song"), action: .media(.next)),
            .init(name: L("Previous track"), hint: L("Goes back one song"), action: .media(.previous)),
            .init(name: L("Volume slider"), hint: L("Slide your finger on the key"), action: .fader(.volume)),
            .init(name: L("Microphone mute"), hint: L("Shows whether you are muted"), action: .system(.micMute)),
            .init(name: L("Microphone slider"), hint: L("Adjusts the input gain"), action: .fader(.mic)),
            .init(name: L("Play a sound"), hint: L("Tap again to stop"), action: .sound(path: "")),
            .init(name: L("Sound mute"), hint: L("Mutes your Mac"), action: .media(.mute)),
            .init(name: L("Volume up"), hint: L("One step per tap"), action: .media(.volumeUp)),
            .init(name: L("Volume down"), hint: L("One step per tap"), action: .media(.volumeDown)),
        ]),
        (L("Your Mac"), [
            .init(name: L("Screenshot"), hint: L("Opens the capture panel"), action: .system(.screenshot)),
            .init(name: L("Show all windows"), hint: "Mission Control", action: .system(.missionControl)),
            .init(name: L("Show desktop"), hint: L("Moves all windows aside"), action: .system(.showDesktop)),
            .init(name: L("Light or dark mode"), hint: L("Switches the appearance"), action: .system(.darkMode)),
            .init(name: L("Lock Mac"), hint: L("Goes to the lock screen"), action: .system(.lockScreen)),
            .init(name: L("Turn off display"), hint: L("Without putting the Mac to sleep"), action: .system(.sleepDisplay)),
            .init(name: L("Emoji picker"), hint: L("Inserts wherever you are typing"), action: .system(.emojiPanel)),
            .init(name: L("Brightness up"), hint: L("Of the Mac’s display"), action: .media(.brightnessUp)),
            .init(name: L("Brightness down"), hint: L("Of the Mac’s display"), action: .media(.brightnessDown)),
        ]),
        (L("Live"), [
            .init(name: L("Timer"), hint: L("Tap to start, hold to reset"), action: .timer(minutes: 25)),
            .init(name: L("Counter"), hint: L("Tap to add, hold to reset"), action: .counter),
            .init(name: L("Clock"), hint: L("Your Mac’s time"), action: .clock),
            .init(name: L("CPU usage"), hint: L("Updates every second"), action: .monitor(.cpu)),
            .init(name: L("Memory usage"), hint: L("Updates every second"), action: .monitor(.memory)),
            .init(name: L("GPU usage"), hint: L("Graphics chip and its memory"), action: .monitor(.gpu)),
            .init(name: L("Temperature"), hint: L("Average of the chip’s sensors"), action: .monitor(.temperature)),
            .init(name: L("Disk space"), hint: L("% used and GB free"), action: .disk(path: "/")),
            .init(name: L("Mac battery"), hint: L("Current charge"), action: .monitor(.battery)),
        ]),
        ("OBS", OBSCommand.allCases.map { CatalogItem(name: $0.title, hint: L("Directly in OBS while it’s open"), action: .obs($0)) }
            + [CatalogItem(name: L("Switch scene"), hint: L("Lights up for the live scene"), action: .obsScene(name: "", index: 0))]),
        (L("Automation"), [
            .init(name: L("Sequence"), hint: L("Several actions in one tap"), action: .multi([])),
            .init(name: L("Toggle"), hint: L("One tap turns on, the next turns off"), action: .toggle(.none, .none)),
            .init(name: L("Web request"), hint: L("Smart home and automations"), action: .request(method: "GET", url: "")),
            .init(name: L("Mac shortcut"), hint: L("Runs a shortcut from the Shortcuts app"), action: .shortcut("")),
            .init(name: L("Terminal command"), hint: L("Runs in zsh"), action: .shell("")),
        ]),
        (L("Navigation"), [
            .init(name: L("Key folder"), hint: L("Opens another grid"), action: .folder(UUID())),
            .init(name: L("Switch profile"), hint: L("Changes the whole deck"), action: .profile(UUID())),
            .init(name: L("Next page"), hint: L("You can also swipe"), action: .nextPage),
            .init(name: L("Previous page"), hint: L("You can also swipe"), action: .previousPage),
            .init(name: L("Back"), hint: L("Leaves the folder"), action: .back),
        ]),
    ] }

    static func matches(_ q: String) -> [(name: String, items: [CatalogItem])] {
        guard !q.isEmpty else { return groups }
        return groups.compactMap { g in
            let hits = g.items.filter { ($0.name + " " + $0.hint).localizedStandardContains(q) }
            return hits.isEmpty ? nil : (g.name, hits)
        }
    }

    /// Actions that make sense inside a sequence or on hold.
    static func simple(allowMulti: Bool) -> [(name: String, items: [CatalogItem])] {
        groups.compactMap { g in
            let items = g.items.filter {
                switch $0.action {
                case .fader, .nowPlaying, .timer, .counter, .clock, .monitor, .disk, .folder, .toggle, .sound: false
                case .multi, .profile, .nextPage, .previousPage, .back: allowMulti
                default: true
                }
            }
            return items.isEmpty ? nil : (g.name, items)
        }
    }
}

/// What travels in a drag and drop.
enum DragPayload {
    static func slot(_ i: Int) -> String { "vibedeck-slot:\(i)" }
    static func action(_ a: DeckAction) -> String {
        "vibedeck-action:" + ((try? JSONEncoder().encode(a)).map { String(decoding: $0, as: UTF8.self) } ?? "")
    }

    enum Drop: Equatable { case slot(Int), action(DeckAction) }

    static func read(_ s: String) -> Drop {
        if s.hasPrefix("vibedeck-slot:"), let i = Int(s.dropFirst(14)) { return .slot(i) }
        if s.hasPrefix("vibedeck-action:"), let a = try? JSONDecoder().decode(DeckAction.self, from: Data(s.dropFirst(16).utf8)) { return .action(a) }
        return .action(.typeText(s))
    }

    static func read(_ url: URL) -> Drop {
        if url.isFileURL { return .action(url.pathExtension == "app" ? .openApp(path: url.path) : .openPath(url.path)) }
        let s = url.absoluteString
        if s.hasPrefix("vibedeck-") || url.scheme == nil { return read(s.removingPercentEncoding ?? s) }
        return .action(.openURL(s))
    }
}
