import CoreImage.CIFilterBuiltins
import SwiftUI

struct ConnectView: View {
    @EnvironmentObject var server: DeckServer
    @Environment(\.dismiss) private var dismiss
    @State private var apk = APKServer()
    @State private var sharing = false

    private var ip: String? { DeckServer.localAddresses.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Conectar celular").font(.title2.weight(.semibold))
            HStack(alignment: .top, spacing: 24) {
                if sharing, let ip, let qr = Self.qr("http://\(ip):\(APKServer.port)\(apk.path)") {
                    Image(nsImage: qr).interpolation(.none).resizable().frame(width: 168, height: 168).padding(10).background(RoundedRectangle(cornerRadius: 14).fill(.white))
                        .accessibilityLabel("QR code para baixar o app Android")
                } else if APKServer.apk != nil, ip != nil {
                    Button { apk.start(); sharing = true } label: {
                        VStack(spacing: 12) { GlyphView(name: "download", size: 34); Text("Instalar ou atualizar\no app no celular").multilineTextAlignment(.center) }
                            .frame(width: 188, height: 188).background(RoundedRectangle(cornerRadius: 14).fill(.quaternary.opacity(0.6))).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                VStack(alignment: .leading, spacing: 14) {
                    step(1, "Coloque o celular no mesmo Wi-Fi deste Mac.")
                    step(2, APKServer.apk != nil ? "Sem o app no celular, clique em Instalar e aponte a câmera para o código. Use só em uma rede de confiança." : "Instale o VibeDeck.apk no celular.")
                    step(3, "Abra o app e toque em \(server.macName).")
                    step(4, "Confira se o mesmo código de 6 dígitos aparece nos dois e aprove em ambos.")
                }
            }
            if let ip {
                HStack { Text("O Mac não apareceu no celular? Digite este endereço no app:").foregroundStyle(.secondary); Text(ip).monospaced().textSelection(.enabled) }.font(.callout)
            } else { Text("Este Mac está sem rede local. Conecte-se ao Wi-Fi para continuar.").foregroundStyle(.orange) }
            if !server.devices.isEmpty {
                Divider()
                ForEach(server.devices) { d in
                    HStack {
                        GlyphView(name: "phone", size: 20)
                        Text(d.name)
                        Text(server.clients.contains { $0.deviceID == d.id } ? "conectado agora" : "visto \(d.lastSeen.formatted(.relative(presentation: .named)))").foregroundStyle(.secondary)
                        Spacer()
                        Button("Esquecer") { server.forget(d) }
                    }
                }
            }
            Text("Novos celulares só podem parear enquanto esta janela estiver aberta. Quem ficar 30 dias sem conectar é esquecido.").font(.caption).foregroundStyle(.secondary)
            HStack { Spacer(); Button("Pronto") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(26).frame(width: 620)
        // Tempo para um download em andamento terminar depois de fechar a janela.
        .onDisappear { let s = apk; DispatchQueue.main.asyncAfter(deadline: .now() + 60) { s.stop() } }
    }

    private func step(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)").monospacedDigit().foregroundStyle(.secondary)
            Text(t).fixedSize(horizontal: false, vertical: true)
        }
    }

    private static func qr(_ s: String) -> NSImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(s.utf8)
        guard let o = f.outputImage, let cg = CIContext().createCGImage(o, from: o.extent) else { return nil }
        return NSImage(cgImage: cg, size: o.extent.size)
    }
}

struct PairView: View {
    @EnvironmentObject var server: DeckServer
    let request: PairRequest
    var body: some View {
        VStack(spacing: 18) {
            Text("\(request.deviceName) quer controlar este Mac").font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            Text(request.code.prefix(3) + " " + request.code.suffix(3)).font(.system(size: 46, weight: .semibold)).monospacedDigit().textSelection(.enabled)
            Text("Aprove só se o celular na sua mão mostrar este mesmo código.").foregroundStyle(.secondary).multilineTextAlignment(.center)
            HStack {
                Button("Recusar", role: .cancel) { server.answerPairing(request, accept: false) }
                Button("O código é igual, aprovar") { server.answerPairing(request, accept: true) }.buttonStyle(.borderedProminent)
            }.controlSize(.large)
        }.padding(30).frame(width: 420).interactiveDismissDisabled()
    }
}
