import SwiftUI

/// O macOS só exibe o pedido de permissão uma vez; este guia funciona sempre.
struct AccessibilityView: View {
    @EnvironmentObject var store: DeckStore
    @Environment(\.dismiss) private var dismiss
    private let app = Bundle.main.bundleURL

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(store.axGranted ? "Acessibilidade liberada" : "Liberar Acessibilidade").font(.title2.weight(.semibold))
            if store.axGranted {
                Text("Atalhos, mídia, captura e bloqueio já funcionam no celular.").foregroundStyle(.secondary)
            } else {
                HStack(alignment: .top, spacing: 22) {
                    VStack(spacing: 6) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 84, height: 84)
                        Text("Arraste-me").font(.caption).foregroundStyle(.secondary)
                    }
                    .onDrag { NSItemProvider(contentsOf: app) ?? NSItemProvider() }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("1.  Clique em Abrir Ajustes.")
                        Text("2.  Se o VibeDeck estiver na lista, ligue a chave dele.")
                        Text("3.  Se não estiver, arraste este ícone para dentro da lista.")
                        Text("4.  Já estava ligado? Selecione o VibeDeck, remova com o botão − e arraste o ícone de novo.")
                    }.fixedSize(horizontal: false, vertical: true)
                }
                Text("Se a chave estiver ligada e este aviso continuar, reabra o VibeDeck.").font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                if !store.axGranted { Button("Reabrir o VibeDeck", action: relaunch) }
                Spacer()
                Button(store.axGranted ? "Pronto" : "Fechar") { dismiss() }
                if !store.axGranted {
                    Button("Abrir Ajustes") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }.buttonStyle(.borderedProminent)
                }
            }
        }.padding(26).frame(width: 540)
    }

    private func relaunch() {
        store.save()
        dismiss()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"", "sh", "\(ProcessInfo.processInfo.processIdentifier)", app.path]
        try? p.run()
        // Espera a folha fechar: com ela aberta, o macOS recusa encerrar.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { NSApp.terminate(nil) }
    }
}
