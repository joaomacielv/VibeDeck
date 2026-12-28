import SwiftUI

/// First launch: US English already selected, or the system language.
struct LanguageView: View {
    @EnvironmentObject var store: DeckStore
    @State private var pick = AppLanguage.english
    private let system = AppLanguage.systemInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Choose your language").font(.title2.weight(.semibold))
            option(.english, "English (US)", nil)
            option(.system, "Use my system language", system.translated ? system.name : "\(system.name) isn’t translated yet, so English will be used")
            Text("You can change this later in the VibeDeck menu.").font(.callout).foregroundStyle(.secondary)
            HStack { Spacer(); Button("Continue") { store.setLanguage(pick) }.keyboardShortcut(.defaultAction) }
        }
        .padding(28).frame(width: 440)
    }

    private func option(_ l: AppLanguage, _ title: String, _ detail: String?) -> some View {
        Button { pick = l } label: {
            HStack(spacing: 12) {
                Image(systemName: pick == l ? "largecircle.fill.circle" : "circle").foregroundStyle(pick == l ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).fontWeight(.medium)
                    if let detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
                }
                Spacer()
            }
            .padding(14).background(RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(pick == l ? 0.9 : 0.4))).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(pick == l ? .isSelected : [])
    }
}
