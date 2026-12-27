import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) { DeckStore.shared.start() }
    // O deck continua funcionando com a janela fechada; o app fica na barra de menus.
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
                .environmentObject(store)
                .environmentObject(store.server)
                .frame(minWidth: 1060, minHeight: 640)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1260, height: 780)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .undoRedo) {
                Button("Desfazer") { store.undo() }.keyboardShortcut("z").disabled(!store.canUndo)
                Button("Refazer") { store.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!store.canRedo)
            }
            CommandGroup(replacing: .newItem) {
                Button("Novo perfil") { store.addProfile() }.keyboardShortcut("n")
                Button("Novo perfil do Zoom") { store.addProfile(.zoom) }
                Button("Novo perfil do OBS") { store.addProfile(.obs) }
                Button("Nova página") { store.addPage() }.keyboardShortcut("t")
                Button("Conectar celular…") { store.showConnect = true }.keyboardShortcut("k")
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
        Text(server.clients.isEmpty ? "Nenhum celular conectado" : server.clients.map(\.deviceName).joined(separator: ", ") + " no ar")
        Divider()
        Picker("Perfil", selection: Binding(get: { store.activeID }, set: { store.selectProfile($0) })) {
            ForEach(store.library.profiles) { Text($0.name).tag($0.id) }
        }.pickerStyle(.inline)
        Divider()
        Button("Abrir editor") { openWindow(id: "main"); NSApp.activate() }
        Toggle("Abrir ao iniciar o Mac", isOn: Binding(get: { atLogin }, set: { on in
            if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
            atLogin = SMAppService.mainApp.status == .enabled
        }))
        Button("Encerrar VibeDeck") { NSApp.terminate(nil) }.keyboardShortcut("q")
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
