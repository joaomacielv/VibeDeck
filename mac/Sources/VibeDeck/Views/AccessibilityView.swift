import SwiftUI

/// macOS only shows the permission request once; this guide always works.
struct AccessibilityView: View {
    @EnvironmentObject var store: DeckStore
    @Environment(\.dismiss) private var dismiss
    private let app = Bundle.main.bundleURL

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(store.axGranted ? L("Accessibility is on") : L("Allow Accessibility")).font(.title2.weight(.semibold))
            if store.axGranted {
                Text(L("Shortcuts, media, capture and lock now work from your phone.")).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .top, spacing: 22) {
                    VStack(spacing: 6) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 84, height: 84)
                        Text(L("Drag me")).font(.caption).foregroundStyle(.secondary)
                    }
                    .onDrag { NSItemProvider(contentsOf: app) ?? NSItemProvider() }
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L("1.  Click Open Settings."))
                        Text(L("2.  If VibeDeck is in the list, turn on its switch."))
                        Text(L("3.  If it isn’t, drag this icon into the list."))
                        Text(L("4.  Was it already on? Select VibeDeck, remove it with the − button, and drag the icon in again."))
                    }.fixedSize(horizontal: false, vertical: true)
                }
                Text(L("If the switch is on and you still see this notice, reopen VibeDeck.")).font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                if !store.axGranted { Button(L("Reopen VibeDeck"), action: relaunch) }
                Spacer()
                Button(store.axGranted ? L("Done") : L("Close")) { dismiss() }
                if !store.axGranted {
                    Button(L("Open Settings")) {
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
        // Waits for the sheet to close: with it open, macOS refuses to quit.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { NSApp.terminate(nil) }
    }
}
