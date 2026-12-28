import SwiftUI

struct MainView: View {
    @EnvironmentObject var store: DeckStore
    @EnvironmentObject var server: DeckServer

    var vibe: Vibe { Vibe.named(store.editing.vibe) }

    var body: some View {
        NavigationSplitView {
            Sidebar().navigationSplitViewColumnWidth(min: 230, ideal: 250, max: 320)
        } detail: {
            VStack(spacing: 0) {
                Notices()
                // The deck imitates the phone's screen: it is never mirrored.
                DeckCanvas().environment(\.layoutDirection, .leftToRight)
            }
            .inspector(isPresented: .constant(true)) {
                InspectorView().inspectorColumnWidth(min: 290, ideal: 310, max: 380)
            }
        }
        .tint(Color(hex: vibe.keys[0]))
        .navigationTitle(store.editing.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { store.showConnect = true } label: {
                    HStack(spacing: 7) {
                        Circle().fill(server.clients.isEmpty ? Color.secondary : Color(hex: "#5BE38A")).frame(width: 8, height: 8)
                        Text(server.clients.first?.deviceName ?? L("Connect phone"))
                    }.padding(.horizontal, 4)
                }
                .help(server.clients.isEmpty ? L("Install and pair the Android app") : L("Phone connected"))
            }
        }
        .sheet(isPresented: $store.showConnect) { ConnectView() }
        .sheet(isPresented: Binding(get: { store.language == nil }, set: { _ in })) { LanguageView().interactiveDismissDisabled() }
        .background {
            // A second sheet over "Connect" would not open; pairing takes priority.
            Color.clear.sheet(item: Binding(get: { store.showConnect ? nil : server.pairing }, set: { _ in })) { PairView(request: $0) }
        }
        .onChange(of: server.pairing?.id) { _, id in
            if id != nil { store.showConnect = false; NSApp.activate(); NSApp.requestUserAttention(.criticalRequest) }
        }
    }
}

/// Notices with the action that solves each one.
struct Notices: View {
    @EnvironmentObject var store: DeckStore
    @EnvironmentObject var server: DeckServer

    @State private var guide = false

    private var needsAX: Bool {
        !store.axGranted && store.library.profiles.contains { $0.pages.contains { $0.keys.values.contains { $0.action.needsAccessibility || $0.hold?.needsAccessibility == true } } }
    }

    var body: some View {
        VStack(spacing: 0) {
            if needsAX {
                row("lock", L("Some keys need the Accessibility permission to press shortcuts for you.")) {
                    Button(L("Allow…")) { ActionRunner.askAccessibility(); guide = true }
                }
            }
            if let f = server.failure { row("broadcast", f) { EmptyView() } }
            if let e = store.lastError { row("bell", e) { Button(L("Close")) { store.dismissError() } } }
        }
        .sheet(isPresented: $guide) { AccessibilityView() }
    }

    private func row(_ glyph: String, _ text: String, @ViewBuilder button: () -> some View) -> some View {
        HStack(spacing: 10) {
            GlyphView(name: glyph, size: 18)
            Text(text).lineLimit(2)
            Spacer()
            button()
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        .background(.quaternary.opacity(0.6))
        .overlay(alignment: .bottom) { Divider() }
    }
}

struct Sidebar: View {
    @EnvironmentObject var store: DeckStore
    @State private var query = ""

    var body: some View {
        List {
            Section(L("Profiles")) {
                ForEach(store.library.profiles) { p in
                    ProfileRow(profile: p)
                        .contentShape(Rectangle())
                        .onTapGesture { store.selectProfile(p.id) }
                        .accessibilityAddTraits(p.id == store.editingID ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { store.selectProfile(p.id) }
                        .listRowBackground(RoundedRectangle(cornerRadius: 7).fill(p.id == store.editingID ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear)).padding(.horizontal, 8))
                        .contextMenu {
                            Button(L("Duplicate")) { store.duplicateProfile(p.id) }
                            Button(L("Delete Profile"), role: .destructive) { store.removeProfile(p.id) }.disabled(store.library.profiles.count < 2)
                        }
                }
                Menu {
                    Button(L("Blank")) { store.addProfile() }
                    Section(L("Ready-Made")) {
                        Button("Zoom") { store.addProfile(.zoom) }
                        Button("OBS") { store.addProfile(.obs) }
                    }
                } label: {
                    HStack(spacing: 10) { GlyphView(name: "plus", size: 16).frame(width: 30); Text(L("New Profile")) }.foregroundStyle(.secondary)
                }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            }
            ForEach(Catalog.matches(query), id: \.name) { g in
                Section(g.name) { ForEach(g.items) { ActionRow(item: $0) } }
            }
            if Catalog.matches(query).isEmpty { Text(L("Nothing for “{0}”", query)).foregroundStyle(.secondary) }
        }
        .listStyle(.sidebar)
        .searchable(text: $query, placement: .sidebar, prompt: L("Search actions"))
    }
}

struct ProfileRow: View {
    @EnvironmentObject var store: DeckStore
    let profile: DeckProfile

    var body: some View {
        HStack(spacing: 10) {
            VibeChip(vibe: Vibe.named(profile.vibe)).frame(width: 30, height: 22)
            Text(profile.name).lineLimit(1)
            Spacer()
            if profile.id == store.activeID, !store.server.clients.isEmpty {
                Text(L("on air")).font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 2)
    }
}

struct VibeChip: View {
    let vibe: Vibe
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(LinearGradient(colors: [Color(hex: vibe.base), Color(hex: vibe.horizon)], startPoint: .top, endPoint: .bottom))
            HStack(spacing: 3) { ForEach(0..<3, id: \.self) { Circle().fill(Color(hex: vibe.keys[$0])).frame(width: 5, height: 5) } }
        }
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.14)))
    }
}

struct ActionRow: View {
    @EnvironmentObject var store: DeckStore
    let item: CatalogItem

    var body: some View {
        HStack(spacing: 10) {
            GlyphView(name: item.action.glyph, size: 19).frame(width: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                Text(item.hint).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onDrag { NSItemProvider(object: DragPayload.action(item.action) as NSString) }
        .onTapGesture(count: 2, perform: add)
        .help(L("Drag onto a key or double-click"))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, add)
    }

    /// Uses the selected empty key or the first free one.
    private func add() {
        let p = store.page
        if let s = store.selected, p.keys[s] == nil { return store.place(item.action, at: s) }
        if let s = (0..<store.editing.rows * store.editing.cols).first(where: { p.keys[$0] == nil }) { store.place(item.action, at: s) } else { NSSound.beep() }
    }
}
