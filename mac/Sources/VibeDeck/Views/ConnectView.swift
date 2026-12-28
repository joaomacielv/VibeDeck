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
            Text(L("Connect phone")).font(.title2.weight(.semibold))
            HStack(alignment: .top, spacing: 24) {
                if sharing, let ip, let qr = Self.qr("http://\(ip):\(APKServer.port)\(apk.path)") {
                    Image(nsImage: qr).interpolation(.none).resizable().frame(width: 168, height: 168).padding(10).background(RoundedRectangle(cornerRadius: 14).fill(.white))
                        .accessibilityLabel(L("QR code to download the Android app"))
                } else if APKServer.apk != nil, ip != nil {
                    Button { apk.start(); sharing = true } label: {
                        VStack(spacing: 12) { GlyphView(name: "download", size: 34); Text(L("Install or update\nthe app on your phone")).multilineTextAlignment(.center) }
                            .frame(width: 188, height: 188).background(RoundedRectangle(cornerRadius: 14).fill(.quaternary.opacity(0.6))).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                VStack(alignment: .leading, spacing: 14) {
                    step(1, L("Put your phone on the same Wi-Fi as this Mac."))
                    step(2, APKServer.apk != nil ? L("If the app isn’t on your phone yet, click Install and point the camera at the code. Only do this on a network you trust.") : L("Install VibeDeck.apk on your phone."))
                    step(3, L("Open the app and tap {0}.", server.macName))
                    step(4, L("Check that both show the same 6-digit code, then approve on both."))
                }
            }
            if let ip {
                HStack { Text(L("Mac not showing on your phone? Enter this address in the app:")).foregroundStyle(.secondary); Text(ip).monospaced().textSelection(.enabled) }.font(.callout)
            } else { Text(L("This Mac has no local network. Connect to Wi-Fi to continue.")).foregroundStyle(.orange) }
            if !server.devices.isEmpty {
                Divider()
                ForEach(server.devices) { d in
                    HStack {
                        GlyphView(name: "phone", size: 20)
                        Text(d.name)
                        Text(server.clients.contains { $0.deviceID == d.id } ? L("connected now") : L("seen {0}", d.lastSeen.formatted(.relative(presentation: .named).locale(AppLanguage.locale)))).foregroundStyle(.secondary)
                        Spacer()
                        Button(L("Forget")) { server.forget(d) }
                    }
                }
            }
            Text(L("New phones can only pair while this window is open. Phones that don’t connect for 30 days are forgotten.")).font(.caption).foregroundStyle(.secondary)
            HStack { Spacer(); Button(L("Done")) { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(26).frame(width: 620)
        // Time for a running download to finish after the window closes.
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
            Text(L("{0} wants to control this Mac", request.deviceName)).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            Text(request.code.prefix(3) + " " + request.code.suffix(3)).font(.system(size: 46, weight: .semibold)).monospacedDigit().textSelection(.enabled)
            Text(L("Approve only if the phone in your hand shows this same code.")).foregroundStyle(.secondary).multilineTextAlignment(.center)
            HStack {
                Button(L("Decline"), role: .cancel) { server.answerPairing(request, accept: false) }
                Button(L("Codes match, approve")) { server.answerPairing(request, accept: true) }.buttonStyle(.borderedProminent)
            }.controlSize(.large)
        }.padding(30).frame(width: 420).interactiveDismissDisabled()
    }
}
