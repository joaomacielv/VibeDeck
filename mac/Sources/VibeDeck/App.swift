import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) { AppLanguage.applyToSystemMenus(); DeckStore.shared.start() }
    // The deck keeps working with the window closed; the app stays in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ n: Notification) { DeckStore.shared.save() }
}

@main
struct VibeDeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = DeckStore.shared

    var body: some Scene {
        Window("VibeDeck", id: "main") {
            MainView()
                .id(store.language)
                .environmentObject(store)
                .environmentObject(store.server)
                .frame(minWidth: 1060, minHeight: 640)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1260, height: 780)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .appSettings) {
                Picker(L("Language"), selection: Binding(get: { store.language ?? .english }, set: { store.setLanguage($0) })) {
                    Text("English (US)").tag(AppLanguage.english)
                    Text(L("System language")).tag(AppLanguage.system)
                }
            }
            CommandGroup(replacing: .undoRedo) {
                Button(L("Undo")) { store.undo() }.keyboardShortcut("z").disabled(!store.canUndo)
                Button(L("Redo")) { store.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!store.canRedo)
            }
            CommandGroup(replacing: .newItem) {
                Button(L("New Profile")) { store.addProfile() }.keyboardShortcut("n")
                Button(L("New Zoom Profile")) { store.addProfile(.zoom) }
                Button(L("New OBS Profile")) { store.addProfile(.obs) }
                Button(L("New Page")) { store.addPage() }.keyboardShortcut("t")
                Button(L("Connect Phone…")) { store.showConnect = true }.keyboardShortcut("k")
            }
        }
        MenuBarExtra("VibeDeck", systemImage: "square.grid.2x2.fill") { MenuBar().environmentObject(store).environmentObject(store.server) }
    }
}

struct MenuBar: View {
    @EnvironmentObject var store: DeckStore
    @EnvironmentObject var server: DeckServer
    @Environment(\.openWindow) private var openWindow
    @State private var atLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Text(server.clients.isEmpty ? L("No phone connected") : server.clients.map(\.deviceName).joined(separator: ", ") + " · " + L("connected now"))
        Divider()
        Picker(L("Profile"), selection: Binding(get: { store.activeID }, set: { store.selectProfile($0) })) {
            ForEach(store.library.profiles) { Text($0.name).tag($0.id) }
        }.pickerStyle(.inline)
        Divider()
        Button(L("Open Editor")) { openWindow(id: "main"); NSApp.activate() }
        Toggle(L("Open at Login"), isOn: Binding(get: { atLogin }, set: { on in
            if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
            atLogin = SMAppService.mainApp.status == .enabled
        }))
        Button(L("Quit VibeDeck")) { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

extension Color {
    init(hex: String) {
        let v = UInt32(hex.dropFirst(), radix: 16) ?? 0xFFFFFF
        self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
    var hex: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }
}
