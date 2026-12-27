import SwiftUI
import UniformTypeIdentifiers

struct InspectorView: View {
    @EnvironmentObject var store: DeckStore
    var body: some View {
        ScrollView {
            Group {
                if store.panelSelected, store.editing.activePanel != nil { PanelInspector() }
                else if store.selectedKey != nil { KeyInspector() }
                else if let s = store.selected { EmptySlot(slot: s) }
                else { ProfileInspector() }
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
        }.id(store.panelSelected ? "panel-\(store.editingID)" : store.selectedKey?.id.uuidString ?? "slot-\(store.selected ?? -1)-\(store.editingID)")
    }
}

struct Field<C: View>: View {
    let label: String
    @ViewBuilder let content: C
    init(_ l: String, @ViewBuilder content: () -> C) { label = l; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) { Text(label).font(.subheadline).foregroundStyle(.secondary); content }
    }
}

struct EmptySlot: View {
    @EnvironmentObject var store: DeckStore
    let slot: Int
    private var picks: [CatalogItem] { Catalog.groups[0].items + [Catalog.groups[1].items[4], Catalog.groups[4].items[0], Catalog.groups[5].items[0]] }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("O que esta tecla faz?").font(.title3.weight(.semibold))
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(picks) { i in
                    Button { store.place(i.action, at: slot) } label: {
                        VStack(alignment: .leading, spacing: 10) { GlyphView(name: i.action.glyph, size: 24); Text(i.name).multilineTextAlignment(.leading) }
                            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading).padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.6))).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            Text("Ou arraste uma ação da lista à esquerda, um app do Finder ou um link do navegador.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct KeyInspector: View {
    @EnvironmentObject var store: DeckStore
    @State private var pickingIcon = false

    var body: some View {
        if let k = store.selectedKey, let slot = store.selected {
            let vibe = Vibe.named(store.editing.vibe), auto = vibe.light(slot: slot, cols: store.editing.cols)
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 14) {
                    Button { pickingIcon = true } label: { KeyTile(key: k, light: store.library.light(k, slot: slot, in: store.editing), size: 84) }
                        .buttonStyle(.plain).help("Trocar ícone").accessibilityLabel("Trocar ícone")
                        .popover(isPresented: $pickingIcon, arrowEdge: .leading) { IconPicker(key: k) }
                    VStack(alignment: .leading, spacing: 8) {
                        TextField(k.action.defaultTitle, text: Binding(get: { k.title }, set: { v in store.updateKey { $0.title = v } })).textFieldStyle(.roundedBorder).accessibilityLabel("Nome da tecla")
                        Toggle("Mostrar nome", isOn: Binding(get: { k.showTitle }, set: { v in store.updateKey(coalesce: false) { $0.showTitle = v } })).toggleStyle(.checkbox)
                        Button("Trocar ícone…") { pickingIcon = true }.buttonStyle(.link)
                    }
                }
                Field("Ao tocar") { ActionEditor(action: Binding(get: { store.selectedKey?.action ?? k.action }, set: { v in store.updateKey { $0.action = v } })) }
                if k.action.kind == "button" {
                    Field("Ao segurar") {
                        if let h = k.hold {
                            ActionEditor(action: Binding(get: { store.selectedKey?.hold ?? h }, set: { v in store.updateKey { $0.hold = v } }))
                            Button("Remover ação de segurar", role: .destructive) { store.updateKey(coalesce: false) { $0.hold = nil } }.buttonStyle(.link)
                        } else { ActionMenu(label: "Adicionar segunda ação", groups: Catalog.simple(allowMulti: true)) { a in store.updateKey(coalesce: false) { $0.hold = a } } }
                    }
                }
                if k.action.kind == "button" {
                    Field("Ao tocar duas vezes") {
                        if let d = k.double {
                            ActionEditor(action: Binding(get: { store.selectedKey?.double ?? d }, set: { v in store.updateKey { $0.double = v } }))
                            Button("Remover toque duplo", role: .destructive) { store.updateKey(coalesce: false) { $0.double = nil } }.buttonStyle(.link)
                        } else { ActionMenu(label: "Adicionar toque duplo", groups: Catalog.simple(allowMulti: true)) { a in store.updateKey(coalesce: false) { $0.double = a } } }
                    }
                }
                Field("Luz") {
                    HStack(spacing: 8) {
                        swatch(auto, on: k.color == nil, label: "Automática") { store.updateKey(coalesce: false) { $0.color = nil } }
                            .overlay { Text("A").font(.caption.bold()).foregroundStyle(.black.opacity(0.7)).allowsHitTesting(false) }
                        ForEach(["#FF5A4F", "#FFB03A", "#8BE04E", "#2FD6C3", "#4BA3FF", "#C77DFF"], id: \.self) { c in
                            swatch(c, on: k.color == c, label: "Cor \(c)") { store.updateKey(coalesce: false) { $0.color = c } }
                        }
                        ColorPicker("Outra cor", selection: Binding(get: { Color(hex: k.color ?? auto) }, set: { v in store.updateKey { $0.color = v.hex } }), supportsOpacity: false).labelsHidden()
                    }
                }
                if store.library.syncLights == true {
                    Text("As luzes estão seguindo a vibe. A cor escolhida aqui volta quando você desligar a sincronização, nas opções do perfil.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                HStack {
                    Button("Testar") { store.test(k) }.buttonStyle(.borderedProminent).foregroundStyle(.black)
                    Spacer()
                    Button("Remover", role: .destructive) { store.removeKey(slot) }
                }
            }
        }
    }

    private func swatch(_ c: String, on: Bool, label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Circle().fill(Color(hex: c)).frame(width: 24, height: 24).overlay(Circle().strokeBorder(.white, lineWidth: on ? 2 : 0).padding(-3)) }
            .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

struct ActionMenu: View {
    let label: String
    let groups: [(name: String, items: [CatalogItem])]
    let pick: (DeckAction) -> Void
    var body: some View {
        Menu(label) {
            ForEach(groups, id: \.name) { g in Section(g.name) { ForEach(g.items) { i in Button(i.name) { pick(i.action) } } } }
        }.fixedSize()
    }
}

struct ActionEditor: View {
    @EnvironmentObject var store: DeckStore
    @Binding var action: DeckAction
    @State private var shortcuts: [String] = []

    var body: some View {
        switch action {
        case .openApp(let path):
            HStack {
                if !path.isEmpty { Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 26, height: 26) }
                Text(path.isEmpty ? "Nenhum app escolhido" : action.defaultTitle).lineLimit(1)
                Spacer()
                Button("Escolher…") { choose([.application], dirs: false, start: "/Applications") { action = .openApp(path: $0.path) } }
            }
        case .openPath(let path):
            HStack {
                Text(path.isEmpty ? "Nada escolhido" : action.defaultTitle).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Escolher…") { choose([.item], dirs: true, start: nil) { action = .openPath($0.path) } }
            }
        case .openURL(let u): TextField("exemplo.com", text: Binding(get: { u }, set: { action = .openURL($0) })).textFieldStyle(.roundedBorder)
        case .hotkey(_, _, let label): HotkeyRecorder(label: label) { action = .hotkey(code: $0, mods: $1, label: $2) }
        case .typeText(let s):
            TextField("O que digitar", text: Binding(get: { s }, set: { action = .typeText($0) }), axis: .vertical).lineLimit(3...8).textFieldStyle(.roundedBorder)
            Text("Não guarde senhas aqui: o texto fica salvo sem criptografia.").font(.caption).foregroundStyle(.secondary)
        case .shell(let s):
            TextField("say \"olá\"", text: Binding(get: { s }, set: { action = .shell($0) }), axis: .vertical).lineLimit(3...8).font(.body.monospaced()).textFieldStyle(.roundedBorder)
            Text("Roda com as suas permissões, a partir da pasta do usuário.").font(.caption).foregroundStyle(.secondary)
        case .shortcut(let n):
            Picker("Atalho", selection: Binding(get: { n }, set: { action = .shortcut($0) })) {
                Text("Escolha um atalho").tag("")
                if !n.isEmpty, !shortcuts.contains(n) { Text(n).tag(n) }
                ForEach(shortcuts, id: \.self) { Text($0).tag($0) }
            }.labelsHidden().task { shortcuts = await ActionRunner.shortcutNames() }
        case .timer(let m):
            Stepper(value: Binding(get: { m }, set: { action = .timer(minutes: $0) }), in: 1...180) { Text("\(m) minutos").monospacedDigit() }
            Text("Toque inicia e pausa. Segure para zerar.").font(.caption).foregroundStyle(.secondary)
        case .disk(let path):
            Picker("Disco", selection: Binding(get: { path }, set: { action = .disk(path: $0) })) {
                if !store.disks.contains(where: { $0.path == path }) { Text(action.defaultTitle + " (desconectado)").tag(path) }
                ForEach(store.disks) { Text($0.name).tag($0.path) }
            }.labelsHidden().onAppear { store.scanDisks() }
            Text("Mostra a % usada e o espaço livre. Discos externos aparecem na lista quando estão conectados.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        case .profile(let id):
            Picker("Perfil", selection: Binding(get: { id }, set: { action = .profile($0) })) {
                if !store.library.profiles.contains(where: { $0.id == id }) { Text("Escolha um perfil").tag(id) }
                ForEach(store.library.profiles) { Text($0.name).tag($0.id) }
            }.labelsHidden()
        case .folder(let id):
            if store.editing.page(id) != nil { Button("Abrir pasta para editar") { store.openPage(id) } } else { Text("Esta pasta foi excluída.").foregroundStyle(.secondary) }
        case .obs(let c):
            HStack(spacing: 8) { GlyphView(name: c.glyph, size: 18); Text(c.title) }
            OBSStatus()
        case .obsScene(let n, let i):
            OBSScenePicker(name: n, index: i) { action = .obsScene(name: $0, index: $1) }
            OBSStatus()
        case .toggle(let a, let b):
            half("Primeiro toque", a) { action = .toggle($0, b) }
            half("Segundo toque", b) { action = .toggle(a, $0) }
        case .sound(let path):
            HStack {
                Text(path.isEmpty ? "Nenhum som escolhido" : action.defaultTitle).lineLimit(1)
                Spacer()
                Button("Escolher…") { choose([.audio], dirs: false, start: "/System/Library/Sounds") { action = .sound(path: $0.path) } }
            }
        case .request(let method, let url):
            Picker("Método", selection: Binding(get: { method }, set: { action = .request(method: $0, url: url) })) { ForEach(["GET", "POST", "PUT"], id: \.self) { Text($0) } }.pickerStyle(.segmented).labelsHidden()
            TextField("casa.local/luz", text: Binding(get: { url }, set: { action = .request(method: method, url: $0) })).textFieldStyle(.roundedBorder)
        case .multi(let steps): StepsEditor(steps: Binding(get: { steps }, set: { action = .multi($0) }))
        default:
            HStack(spacing: 8) { GlyphView(name: action.glyph, size: 18); Text(Catalog.groups.flatMap(\.items).first { $0.action == action }?.name ?? action.defaultTitle) }
        }
    }

    private func half(_ title: String, _ a: DeckAction, _ set: @escaping (DeckAction) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text(title).fontWeight(.medium); Spacer(); ActionMenu(label: a == .none ? "Escolher ação" : "Trocar", groups: Catalog.simple(allowMulti: true), pick: set) }
            if a != .none { AnyView(ActionEditor(action: Binding(get: { a }, set: set))) }
        }.padding(10).background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.5)))
    }

    private func choose(_ types: [UTType], dirs: Bool, start: String?, _ done: @escaping (URL) -> Void) {
        let p = NSOpenPanel()
        p.allowedContentTypes = types
        p.canChooseDirectories = dirs
        if let start { p.directoryURL = URL(fileURLWithPath: start) }
        if p.runModal() == .OK, let u = p.url { done(u) }
    }
}

struct StepsEditor: View {
    @Binding var steps: [ActionStep]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(steps.enumerated()), id: \.element.id) { i, s in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("\(i + 1)").monospacedDigit().foregroundStyle(.secondary)
                        Text(Catalog.groups.flatMap(\.items).first { $0.action.glyph == s.action.glyph }?.name ?? s.action.defaultTitle).fontWeight(.medium)
                        Spacer()
                        icon("Subir", "left", 90) { steps.swapAt(i, i - 1) }.disabled(i == 0)
                        icon("Remover passo", "cross", 0) { steps.removeAll { $0.id == s.id } }
                    }
                    AnyView(ActionEditor(action: Binding(get: { steps.first { $0.id == s.id }?.action ?? s.action }, set: { v in if let n = steps.firstIndex(where: { $0.id == s.id }) { steps[n].action = v } })))
                    if i < steps.count - 1 {
                        Stepper(value: Binding(get: { s.delay }, set: { v in if let n = steps.firstIndex(where: { $0.id == s.id }) { steps[n].delay = v } }), in: 0...30, step: 0.1) {
                            Text("Esperar \(s.delay.formatted(.number.precision(.fractionLength(1)))) s").foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }.padding(10).background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.5)))
            }
            ActionMenu(label: "Adicionar passo", groups: Catalog.simple(allowMulti: false)) { steps.append(ActionStep(action: $0)) }
        }
    }
    private func icon(_ label: String, _ g: String, _ deg: Double, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { GlyphView(name: g, size: 14).rotationEffect(.degrees(deg)).frame(width: 22, height: 22).contentShape(Rectangle()) }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

struct HotkeyRecorder: View {
    let label: String
    let done: (UInt16, UInt, String) -> Void
    @State private var monitor: Any?

    var body: some View {
        Button { monitor == nil ? start() : stop() } label: {
            Text(monitor != nil ? "Aperte a combinação…" : label.isEmpty ? "Gravar atalho" : label)
                .font(label.isEmpty || monitor != nil ? .body : .title3.weight(.medium)).frame(maxWidth: .infinity, minHeight: 30)
        }.controlSize(.large).onDisappear(perform: stop)
    }

    private func start() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let m = e.modifierFlags.intersection([.command, .option, .control, .shift, .function])
            // Setas e teclas F já trazem o "fn" embutido; não faz parte do que a pessoa apertou.
            let shown = Self.names[e.keyCode] != nil ? m.subtracting(.function) : m
            done(e.keyCode, m.rawValue, Self.describe(e, shown))
            stop()
            return nil
        }
    }
    private func stop() { if let m = monitor { NSEvent.removeMonitor(m); monitor = nil } }

    private static let names: [UInt16: String] = [36: "↩", 48: "⇥", 49: "Espaço", 51: "⌫", 53: "Esc", 76: "⌤", 117: "⌦", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟", 123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"]
    private static func describe(_ e: NSEvent, _ m: NSEvent.ModifierFlags) -> String {
        (m.contains(.function) ? "fn " : "") + (m.contains(.control) ? "⌃" : "") + (m.contains(.option) ? "⌥" : "") + (m.contains(.shift) ? "⇧" : "") + (m.contains(.command) ? "⌘" : "")
            + (names[e.keyCode] ?? (e.characters(byApplyingModifiers: []) ?? "?").uppercased())
    }
}

struct IconPicker: View {
    @EnvironmentObject var store: DeckStore
    @Environment(\.dismiss) private var dismiss
    let key: DeckKey
    @State private var emoji = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("Automático") { set(.auto) }
                Button("Imagem…") {
                    let p = NSOpenPanel(); p.allowedContentTypes = [.image]
                    if p.runModal() == .OK, let u = p.url, let i = NSImage(contentsOf: u), let h = store.importImage(i) { set(.image(h)) }
                }
                Spacer()
                TextField("Emoji", text: $emoji).textFieldStyle(.roundedBorder).frame(width: 80)
                    .onChange(of: emoji) { _, v in if let c = v.last { set(.emoji(String(c))) } }
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(38), spacing: 4), count: 8), spacing: 4) {
                    ForEach(Glyphs.all, id: \.name) { g in
                        Button { set(.glyph(g.name)) } label: {
                            GlyphView(name: g.name, size: 22).frame(width: 38, height: 38)
                                .background(RoundedRectangle(cornerRadius: 8).fill(key.icon == .glyph(g.name) ? AnyShapeStyle(.tint.opacity(0.4)) : AnyShapeStyle(.clear))).contentShape(Rectangle())
                        }.buttonStyle(.plain).help(g.name).accessibilityLabel(g.name)
                    }
                }
            }.frame(height: 270)
        }.padding(14).frame(width: 364)
    }
    private func set(_ i: KeyIcon) { store.updateKey(coalesce: false) { $0.icon = i }; dismiss() }
}

struct ProfileInspector: View {
    @EnvironmentObject var store: DeckStore
    private let sizes = [(2, 4), (3, 5), (3, 6), (3, 7), (4, 6), (4, 8)]

    var body: some View {
        let p = store.editing
        VStack(alignment: .leading, spacing: 20) {
            Field("Nome do perfil") { TextField("Nome", text: Binding(get: { p.name }, set: { v in store.updateProfile(coalesce: true) { $0.name = v } })).textFieldStyle(.roundedBorder) }
            Field("Tamanho da grade") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(sizes.map { store.library.posture(p) == .port ? "\($0.0)×\($0.1)" : "\($0.1)×\($0.0)" }, id: \.self) { s in
                        let n = s.split(separator: "×").compactMap { Int($0) }, on = p.cols == n[0] && p.rows == n[1]
                        Button { store.resizeGrid(cols: n[0], rows: n[1]) } label: {
                            Text(s).monospacedDigit().frame(maxWidth: .infinity, minHeight: 34).background(RoundedRectangle(cornerRadius: 9).fill(on ? AnyShapeStyle(.tint.opacity(0.35)) : AnyShapeStyle(.quaternary.opacity(0.6)))).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            HStack(spacing: 14) {
                Stepper("\(p.cols) colunas", value: Binding(get: { p.cols }, set: { store.resizeGrid(cols: $0, rows: p.rows) }), in: 1...10)
                Stepper("\(p.rows) linhas", value: Binding(get: { p.rows }, set: { store.resizeGrid(cols: p.cols, rows: $0) }), in: 1...10)
            }.monospacedDigit()
            FitButton()
            Field("Posição do celular") {
                Picker("Posição do celular", selection: Binding(get: { store.library.posture(p) }, set: { store.setOrientation($0) })) { ForEach(Posture.allCases, id: \.self) { Text($0.name).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                Text("Vale para todos os perfis. As teclas mantêm a ordem ao virar.").font(.caption).foregroundStyle(.secondary)
            }
            Field("Faixa digital") {
                if let q = p.activePanel {
                    HStack { Text("\(Int((q.share * 100).rounded()))% da tela, \(q.side.name.lowercased())"); Spacer(); Button("Personalizar…") { store.selectPanel() } }
                } else {
                    Button("Adicionar faixa…") { store.showPanel(true) }
                    Text("Uma telinha com infos ao vivo, animação ou vídeo, só neste perfil.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Field("Formato das teclas") {
                Picker("Formato", selection: Binding(get: { store.library.shape ?? .square }, set: { v in store.mutate { $0.shape = v } })) {
                    ForEach(KeyShape.allCases, id: \.self) { Text($0.name).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
            Toggle("Ícones grandes", isOn: Binding(get: { store.library.fillIcons == true }, set: { v in store.mutate { $0.fillIcons = v } }))
            Toggle("Medidores com gráfico ao vivo", isOn: Binding(get: { store.library.plainMeters != true }, set: { v in store.mutate { $0.plainMeters = v ? nil : true } }))
            Toggle("Luzes seguem a vibe", isOn: Binding(get: { store.library.syncLights == true }, set: { v in store.mutate { $0.syncLights = v } }))
                .help("Todas as teclas usam as cores da vibe, mesmo as que têm cor própria")
            Field("Entrar sozinho quando usar") {
                ForEach(p.linkedApps, id: \.self) { id in
                    let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                    HStack {
                        if let url { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 22, height: 22) }
                        Text(url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id)
                        Spacer()
                        Button("Remover") { store.updateProfile { $0.linkedApps.removeAll { $0 == id } } }.buttonStyle(.link)
                    }
                }
                Button("Vincular app…") {
                    let o = NSOpenPanel(); o.allowedContentTypes = [.application]; o.directoryURL = URL(fileURLWithPath: "/Applications")
                    if o.runModal() == .OK, let u = o.url, let id = Bundle(url: u)?.bundleIdentifier, !p.linkedApps.contains(id) { store.updateProfile { $0.linkedApps.append(id) } }
                }
                Text("O celular troca para este perfil quando o app vinculado vem para a frente.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            Field("Celular") {
                Picker("Escurecer a tela", selection: Binding(get: { store.library.restMinutes }, set: { v in store.mutate { $0.restMinutes = v } })) {
                    Text("Nunca").tag(0); ForEach([1, 5, 15, 30], id: \.self) { Text("Após \($0) min").tag($0) }
                }
                Toggle("Vibrar ao tocar", isOn: Binding(get: { store.library.haptics }, set: { v in store.mutate { $0.haptics = v } }))
            }
        }
    }
}
