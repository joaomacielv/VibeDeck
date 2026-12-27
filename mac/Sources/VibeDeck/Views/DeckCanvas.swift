import SwiftUI
import UniformTypeIdentifiers

struct DeckCanvas: View {
    @EnvironmentObject var store: DeckStore
    @FocusState private var focused: Bool
    @State private var over: Int?

    private var profile: DeckProfile { store.editing }
    private var vibe: Vibe { Vibe.named(profile.vibe) }

    var body: some View {
        VStack(spacing: 18) {
            VibePicker()
            GeometryReader { geo in deck(in: geo.size).frame(maxWidth: .infinity, maxHeight: .infinity) }
            if profile.activePanel != nil { StripBar() }
            PageBar()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor).onTapGesture { store.selected = nil; store.panelSelected = false })
    }

    private func deck(in area: CGSize) -> some View {
        let port = store.library.posture(profile) == .port
        let ratio = port ? 1 / store.phoneRatio : store.phoneRatio
        let width = min(area.width, area.height * ratio, 980), height = width / ratio
        let usable = CGSize(width: width, height: height * (1 - DeckLayout.footer(port ? .port : .land)))
        let split = PanelSplit(size: usable, panel: profile.panel), g = split.grid
        let l = DeckLayout(width: g.width, height: g.height, rows: profile.rows, cols: profile.cols, shape: store.library.shape ?? .square)
        let body = RoundedRectangle(cornerRadius: min(width, height) * 0.09, style: .continuous)
        return ZStack(alignment: .topLeading) {
            body.fill(LinearGradient(stops: [.init(color: Color(hex: vibe.base), location: 0.25), .init(color: Color(hex: vibe.horizon), location: 1)], startPoint: .top, endPoint: .bottom))
            GlowLayer(library: store.library, profile: profile, page: store.page, layout: l, origin: g.origin, flashes: store.flashes).allowsHitTesting(false)
            ZStack(alignment: .topLeading) {
                ForEach(0..<profile.rows * profile.cols, id: \.self) { slot in
                    slotView(slot, l)
                        .frame(width: l.w, height: l.h)
                        .offset(x: l.left + CGFloat(slot % profile.cols) * (l.w + l.gap), y: l.top + CGFloat(slot / profile.cols) * (l.h + l.gap))
                }
            }
            .frame(width: g.width, height: g.height, alignment: .topLeading).offset(x: g.minX, y: g.minY)
            if let f = split.panel, let p = store.panel(profile) { PanelPreview(panel: p, frame: f, area: usable) }
        }
        .frame(width: width, height: height)
        .clipShape(body)
        .coordinateSpace(name: "deck")
        .overlay(body.strokeBorder(.white.opacity(0.1)))
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onMoveCommand(perform: move)
        .onDeleteCommand { if let s = store.selected { store.removeKey(s) } }
        .onExitCommand { store.selected = nil }
    }

    @ViewBuilder private func slotView(_ slot: Int, _ l: DeckLayout) -> some View {
        let key = store.page.keys[slot]
        let cell = min(l.w, l.h), radius = l.h * 0.2
        Group {
            if let key {
                KeyTile(key: key, light: store.library.light(key, slot: slot, in: profile), size: min(l.h, l.w * 1.1), width: l.w, height: l.h)
                    .onDrag { NSItemProvider(object: DragPayload.slot(slot) as NSString) }
            } else {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.black.opacity(0.22))
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.07)))
                    .overlay { if over == slot || store.selected == slot { GlyphView(name: "plus", size: cell * 0.26).foregroundStyle(.white.opacity(0.7)) } }
            }
        }
        .overlay {
            if store.selected == slot || over == slot {
                RoundedRectangle(cornerRadius: radius + 4, style: .continuous).strokeBorder(.white, lineWidth: 2).padding(-5)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if let key { if case .folder(let id) = key.action { store.openPage(id) } else { store.test(key) } } }
        .simultaneousGesture(TapGesture().onEnded { store.selected = slot; focused = true })
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: Binding(get: { over == slot }, set: { over = $0 ? slot : (over == slot ? nil : over) })) { drop($0, on: slot) }
        .contextMenu {
            if let key {
                Button("Testar agora") { store.test(key) }
                Button("Duplicar") { store.duplicateKey(slot) }
                Divider()
                Button("Remover", role: .destructive) { store.removeKey(slot) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tecla \(slot + 1): \(key?.displayTitle ?? "vazia")")
        .accessibilityAddTraits(store.selected == slot ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { store.selected = slot }
    }

    private func move(_ d: MoveCommandDirection) {
        let n = profile.rows * profile.cols, s = store.selected ?? 0
        let t: Int
        switch d {
        case .left: t = s % profile.cols == 0 ? s : s - 1
        case .right: t = s % profile.cols == profile.cols - 1 ? s : s + 1
        case .up: t = s - profile.cols
        case .down: t = s + profile.cols
        @unknown default: t = s
        }
        if (0..<n).contains(t) { store.selected = t }
    }

    private func drop(_ providers: [NSItemProvider], on slot: Int) -> Bool {
        guard let p = providers.first else { return false }
        // O macOS oferece até texto puro como URL, então quem decide é o conteúdo.
        if p.canLoadObject(ofClass: URL.self) {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in apply(DragPayload.read(url), on: slot) }
            }
            return true
        }
        _ = p.loadObject(ofClass: NSString.self) { s, _ in
            guard let s = s as? String else { return }
            Task { @MainActor in apply(DragPayload.read(s), on: slot) }
        }
        return true
    }

    private func apply(_ d: DragPayload.Drop, on slot: Int) {
        switch d {
        case .slot(let from): store.swapKeys(from, slot)
        case .action(let a): store.place(a, at: slot)
        }
    }
}

/// A luz que vaza por trás das teclas. Um toque solta uma onda que acende as vizinhas.
struct GlowLayer: View {
    let library: DeckLibrary
    let profile: DeckProfile
    let page: DeckPage
    let layout: DeckLayout
    let origin: CGPoint // canto da área dos botões
    let flashes: [UUID: Date]
    @State private var moving = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(paused: !moving || still)) { tl in
            let w = layout.w, h = layout.h
            Canvas { ctx, _ in
                func center(_ s: Int) -> CGPoint {
                    CGPoint(x: origin.x + layout.left + CGFloat(s % profile.cols) * (w + layout.gap) + w / 2, y: origin.y + layout.top + CGFloat(s / profile.cols) * (h + layout.gap) + h / 2)
                }
                let origins = page.keys.compactMap { s, k in flashes[k.id].map { (center(s), tl.date.timeIntervalSince($0)) } }.filter { $0.1 >= 0 && $0.1 < 1.4 }
                for (s, k) in page.keys where s < profile.rows * profile.cols {
                    let c = center(s)
                    var boost = 0.0
                    if !still { for (o, t) in origins { boost = max(boost, Self.wave(distance: hypot((c.x - o.x) / w, (c.y - o.y) / h), t: t)) } }
                    let r = h * (0.86 + 0.25 * boost)
                    let color = Color(hex: library.light(k, slot: s, in: profile))
                    var g = ctx
                    g.translateBy(x: c.x, y: c.y)
                    g.scaleBy(x: w / h, y: 1)
                    g.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
                           with: .radialGradient(Gradient(colors: [color.opacity(0.42 + 0.5 * boost), color.opacity(0)]), center: .zero, startRadius: h * 0.3, endRadius: r))
                }
            }
        }
        .task(id: flashes) { guard !flashes.isEmpty else { return }; moving = true; try? await Task.sleep(for: .seconds(1.5)); if !Task.isCancelled { moving = false } }
    }

    static func wave(distance d: Double, t: Double) -> Double {
        let x = t - d * 0.09
        guard x > 0 else { return 0 }
        return min(1, x / 0.06) * exp(-x * 5) * exp(-d * 0.35)
    }
}

struct KeyTile: View {
    @EnvironmentObject var store: DeckStore
    let key: DeckKey
    let light: String
    var size: CGFloat
    var width: CGFloat?
    var height: CGFloat?

    var body: some View {
        let c = Color(hex: light), v = store.live[key.id.uuidString], tint = store.appTint(key)
        let shape = RoundedRectangle(cornerRadius: size * 0.2, style: .continuous)
        ZStack {
            shape.fill(Color(white: 0.07).opacity(0.9))
            if let tint { shape.fill(LinearGradient(colors: [Color(hex: tint).opacity(0.22), Color(hex: tint).opacity(0.5)], startPoint: .top, endPoint: .bottom)) }
            else { shape.fill(LinearGradient(colors: [c.opacity(0.05), c.opacity(v?.on == true ? 0.6 : 0.26)], startPoint: .top, endPoint: .bottom)) }
            if case .fader = key.action {
                VStack(spacing: 0) { Spacer(minLength: 0); Rectangle().fill(c.opacity(0.8)).frame(height: (height ?? size) * (v?.level ?? 0)) }.clipShape(shape)
            }
            if let g = v?.graph { GraphView(points: g, bars: v?.bars == true, color: c, area: v?.detail == nil ? 0.42 : 0.26).clipShape(shape) }
            if let art { full(art, on: v?.on == true, c) } else { content(v, c) }
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.2), c.opacity(0.4)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .frame(width: width ?? size, height: height ?? size)
    }

    private var filled: Bool { store.library.fillIcons == true }
    /// Imagem que ocupa a tecla inteira.
    private var art: NSImage? {
        guard filled, store.appTint(key) == nil, key.action.kind == "button", case .image(let h) = store.resolvedIcon(key) else { return nil }
        return store.image(h)
    }

    private func full(_ img: NSImage, on: Bool, _ c: Color) -> some View {
        Color.clear
            .overlay { Image(nsImage: img).resizable().scaledToFill() }
            .overlay {
                if key.showTitle { LinearGradient(stops: [.init(color: .clear, location: 0.5), .init(color: .black.opacity(0.78), location: 1)], startPoint: .top, endPoint: .bottom) }
            }
            .overlay(alignment: .bottom) {
                if key.showTitle { Text(store.title(key)).font(.system(size: max(9, size * 0.125), weight: .semibold)).foregroundStyle(.white).lineLimit(1).padding(.horizontal, size * 0.08).padding(.bottom, size * 0.07) }
            }
            .clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
            .overlay { if on { RoundedRectangle(cornerRadius: size * 0.2, style: .continuous).strokeBorder(c, lineWidth: 3) } }
    }

    @ViewBuilder private func content(_ v: LiveValue?, _ c: Color) -> some View {
        if let t = v?.text, v?.graph != nil || v?.detail != nil { meter(t, v, c) } else { plain(v, c) }
    }

    /// Medidor: nome em cima, valor grande e, embaixo, o gráfico (desenhado atrás) ou a barra.
    private func meter(_ t: String, _ v: LiveValue?, _ c: Color) -> some View {
        VStack(spacing: size * 0.01) {
            if key.showTitle { Text(store.title(key)).font(.system(size: max(9, size * 0.12), weight: .medium)).foregroundStyle(.white.opacity(0.8)) }
            Text(t).font(.system(size: size * (key.action == .nowPlaying ? 0.16 : 0.27), weight: .semibold)).monospacedDigit().foregroundStyle(.white)
            if let d = v?.detail { Text(d).font(.system(size: max(8, size * 0.115))).monospacedDigit().foregroundStyle(.white.opacity(0.86)) }
            if v?.graph == nil, let l = v?.level {
                Capsule().fill(.white.opacity(0.16)).overlay(alignment: .leading) { GeometryReader { Capsule().fill(c).frame(width: $0.size.width * l) } }
                    .frame(width: size * 0.7, height: max(4, size * 0.06)).padding(.top, size * 0.05)
            }
        }.lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, size * 0.07).padding(.top, size * 0.08)
            .frame(maxHeight: .infinity, alignment: v?.graph == nil ? .center : .top)
    }

    private func plain(_ v: LiveValue?, _ c: Color) -> some View {
        VStack(spacing: size * 0.06) {
            if key.action.kind == "live", let t = v?.text {
                Text(t).font(.system(size: size * 0.27, weight: .semibold)).monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                if let l = v?.level {
                    Capsule().fill(.white.opacity(0.16)).overlay(alignment: .leading) { GeometryReader { Capsule().fill(c).frame(width: $0.size.width * l) } }
                        .frame(width: size * 0.62, height: max(3, size * 0.04))
                }
            } else if store.appTint(key) != nil, case .image(let h) = store.resolvedIcon(key), let i = store.image(h) {
                let side = size * (filled ? (key.showTitle ? 0.58 : 0.78) : 0.46)
                Image(nsImage: i).resizable().interpolation(.high).scaledToFit().frame(width: side, height: side).shadow(color: .black.opacity(0.35), radius: size * 0.03, y: size * 0.015)
            } else { IconView(icon: store.resolvedIcon(key), size: size * (filled && key.action.kind == "button" ? 0.56 : 0.4)) }
            if key.showTitle {
                Text(store.title(key)).font(.system(size: max(9, size * 0.115), weight: .medium)).foregroundStyle(.white.opacity(0.86)).lineLimit(1)
            }
        }.padding(.horizontal, size * 0.07)
    }
}

/// Mesmo desenho de Graph, em DeckScreen.kt: o ponto mais novo fica à direita.
struct GraphView: View {
    let points: [Double], bars: Bool, color: Color
    var area: CGFloat = 0.42 // parte da altura que o gráfico usa
    var body: some View {
        Canvas { ctx, s in
            let n = Vitals.points, step = s.width / CGFloat(n - 1), area = s.height * area
            func x(_ i: Int) -> CGFloat { s.width - CGFloat(points.count - 1 - i) * step }
            func y(_ v: Double) -> CGFloat { s.height - max(0.02, v) * area }
            if bars {
                for (i, v) in points.enumerated() {
                    ctx.fill(Path(CGRect(x: x(i) - step * 0.8, y: y(v), width: step * 0.75, height: s.height - y(v))), with: .color(color.opacity(0.85)))
                }
            } else if let last = points.last {
                var line = Path()
                line.move(to: CGPoint(x: x(0), y: y(points[0])))
                for (i, v) in points.enumerated().dropFirst() { line.addLine(to: CGPoint(x: x(i), y: y(v))) }
                line.addLine(to: CGPoint(x: s.width, y: y(last)))
                var fill = line
                fill.addLine(to: CGPoint(x: s.width, y: s.height)); fill.addLine(to: CGPoint(x: x(0), y: s.height)); fill.closeSubpath()
                ctx.fill(fill, with: .color(color.opacity(0.3)))
                ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: max(1.5, s.height * 0.02), lineJoin: .round))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct IconView: View {
    @EnvironmentObject var store: DeckStore
    let icon: KeyIcon
    let size: CGFloat
    var body: some View {
        switch icon {
        case .glyph(let g): GlyphView(name: g, size: size).foregroundStyle(.white)
        case .emoji(let e): Text(e).font(.system(size: size * 0.86)).frame(height: size)
        case .image(let h):
            if let i = store.image(h) { Image(nsImage: i).resizable().scaledToFit().frame(width: size * 1.2, height: size * 1.2).frame(height: size) }
        case .auto: EmptyView()
        }
    }
}

struct VibePicker: View {
    @EnvironmentObject var store: DeckStore
    var body: some View {
        HStack(spacing: 8) {
            ForEach(Vibe.all) { v in
                let on = v.id == store.editing.vibe
                Button { store.updateProfile { $0.vibe = v.id } } label: {
                    HStack(spacing: 8) {
                        VibeChip(vibe: v).frame(width: 34, height: 22)
                        if on { Text(v.name).fontWeight(.medium) }
                    }
                    .padding(5).padding(.trailing, on ? 6 : 0)
                    .background(RoundedRectangle(cornerRadius: 10).fill(on ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Vibe \(v.name)").accessibilityLabel("Vibe \(v.name)").accessibilityAddTraits(on ? .isSelected : [])
            }
        }.animation(.snappy(duration: 0.2), value: store.editing.vibe)
    }
}

struct PageBar: View {
    @EnvironmentObject var store: DeckStore
    var body: some View {
        let page = store.page
        HStack(spacing: 8) {
            if page.isFolder {
                Button { store.openPage(store.editing.pages.first { $0.keys.values.contains { $0.action == .folder(page.id) } }?.id ?? store.editing.mainPages[0].id) } label: {
                    HStack(spacing: 6) { GlyphView(name: "left", size: 14); Text("Sair da pasta") }
                }
                TextField("Nome da pasta", text: Binding(get: { page.name }, set: { n in store.updatePage(coalesce: true) { $0.name = n } })).textFieldStyle(.roundedBorder).frame(width: 160)
            } else {
                ForEach(Array(store.editing.mainPages.enumerated()), id: \.element.id) { i, p in
                    Button { store.openPage(p.id) } label: {
                        Text("\(i + 1)").monospacedDigit().frame(width: 30, height: 26)
                            .background(RoundedRectangle(cornerRadius: 7).fill(p.id == page.id ? AnyShapeStyle(.tint.opacity(0.35)) : AnyShapeStyle(.quaternary.opacity(0.6))))
                    }
                    .buttonStyle(.plain).accessibilityLabel("Página \(i + 1)")
                    .contextMenu { Button("Excluir página", role: .destructive) { store.removePage(p.id) }.disabled(store.editing.mainPages.count < 2) }
                }
                Button { store.addPage() } label: { GlyphView(name: "plus", size: 14).frame(width: 30, height: 26).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Nova página").accessibilityLabel("Nova página")
                if store.editing.activePanel == nil { Button("Adicionar faixa digital") { store.showPanel(true) }.padding(.leading, 12) }
            }
        }.frame(height: 28)
    }
}
