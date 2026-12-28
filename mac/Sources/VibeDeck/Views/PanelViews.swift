import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// The strip as the phone shows it. Same drawing as Panel.kt.
struct PanelTile: View {
    @EnvironmentObject var store: DeckStore
    let panel: DeckPanel, vibe: Vibe, size: CGSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(size.width, size.height, 200) * 0.12, style: .continuous)
        let cols = DeckPanel.columns(panel.items.count, aspect: size.width / max(1, size.height)), rows = max(1, (panel.items.count + cols - 1) / cols)
        let unit = size.width / (rows == 1 ? max(1, panel.items.reduce(0) { $0 + DeckPanel.weight($1.action, rows: 1) }) : CGFloat(cols))
        ZStack {
            Color.black.opacity(0.45)
            switch panel.background {
            case .glow: LinearGradient(colors: [Color(hex: vibe.keys[0]).opacity(0.1), Color(hex: vibe.keys[1]).opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing)
            case .aurora, .waves: Ambient(waves: panel.background == .waves, colors: vibe.keys.map { Color(hex: $0) })
            case .video:
                if let m = panel.media { LoopingVideo(url: store.mediaURL(m), playing: store.animating).id(m) } else { Text(L("Choose a video or GIF")).foregroundStyle(.secondary) }
            }
            if panel.background == .video, !panel.items.isEmpty { Color.black.opacity(0.35) }
            VStack(spacing: 0) {
                ForEach(0..<rows, id: \.self) { r in
                    HStack(spacing: 0) {
                        ForEach(Array(panel.items.enumerated()).filter { $0.offset / cols == r }, id: \.element.id) { i, k in
                            PanelItem(key: k, color: Color(hex: store.library.syncLights == true ? vibe.keys[i % vibe.keys.count] : k.color ?? vibe.keys[i % vibe.keys.count]),
                                      w: unit * DeckPanel.weight(k.action, rows: rows), h: size.height / CGFloat(rows))
                        }
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height).clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.14)))
    }
}

private struct PanelItem: View {
    @EnvironmentObject var store: DeckStore
    let key: DeckKey, color: Color, w: CGFloat, h: CGFloat
    @ViewBuilder var body: some View {
        let v = store.live[key.id.uuidString], u = min(h, w / 1.5)
        let text = v?.text ?? { if case .fader = key.action { "\(Int(((v?.level ?? 0) * 100).rounded()))%" } else { nil } }()
        if key.action.kind == "button" { button(v, u) }
        else if key.action == .nowPlaying { track(v, u) }
        else { info(v, u, text) }
    }

    /// Shortcut inside the strip: icon on top, name below; lights up when it is on.
    private func button(_ v: LiveValue?, _ u: CGFloat) -> some View {
        VStack(spacing: u * 0.08) {
            IconView(icon: store.resolvedIcon(key), size: u * 0.38)
            Text(store.title(key)).font(.system(size: u * 0.13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white).frame(width: w * 0.9, height: h * 0.8)
        .background(RoundedRectangle(cornerRadius: u * 0.14, style: .continuous).fill(LinearGradient(colors: [color.opacity(v?.on == true ? 0.5 : 0.12), color.opacity(v?.on == true ? 0.75 : 0.32)], startPoint: .top, endPoint: .bottom)))
        .frame(width: w, height: h)
    }

    private func track(_ v: LiveValue?, _ u: CGFloat) -> some View {
        HStack(spacing: u * 0.1) {
            if case .image(let a) = store.resolvedIcon(key), let i = store.image(a) {
                Image(nsImage: i).resizable().scaledToFit().frame(width: min(h * 0.62, w * 0.36)).clipShape(RoundedRectangle(cornerRadius: u * 0.07, style: .continuous))
            } else { GlyphView(name: "music", size: u * 0.34) }
            VStack(alignment: .leading, spacing: u * 0.05) {
                Text(v?.text ?? "").font(.system(size: u * 0.16, weight: .bold))
                Text(v?.detail ?? "").font(.system(size: u * 0.13)).opacity(0.8)
                if let l = v?.level { Capsule().fill(.white.opacity(0.22)).overlay(alignment: .leading) { GeometryReader { Capsule().fill(color).frame(width: $0.size.width * l) } }.frame(height: max(3, u * 0.05)) }
            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.white).padding(.horizontal, w * 0.07).frame(width: w, height: h)
    }

    private func info(_ v: LiveValue?, _ u: CGFloat, _ text: String?) -> some View {
        VStack(alignment: .leading, spacing: u * 0.05) {
            HStack(spacing: 4) {
                Text(store.title(key)).fontWeight(.semibold)
                Spacer(minLength: 0)
                if let d = v?.detail { Text(d).font(.system(size: u * 0.12)).opacity(0.8).fixedSize() }
            }.font(.system(size: u * 0.13))
            HStack(spacing: u * 0.08) {
                IconView(icon: store.resolvedIcon(key), size: u * 0.3)
                Spacer(minLength: 0)
                if let text { Text(text).font(.system(size: u * 0.28, weight: .bold)).monospacedDigit().minimumScaleFactor(0.6) }
                else if v?.on == true { Circle().fill(color).frame(width: u * 0.12, height: u * 0.12) }
            }
            // Fixed height: names and values stay aligned across items.
            Group {
            if let g = v?.graph { GraphView(points: g, bars: v?.bars == true, color: color, area: 1) }
            else if let l = v?.level { Capsule().fill(.white.opacity(0.22)).overlay(alignment: .leading) { GeometryReader { Capsule().fill(color).frame(width: $0.size.width * l) } }.frame(height: max(4, u * 0.07)) }
            else { Color.clear }
            }.frame(height: h * 0.2)
        }
        .lineLimit(1).foregroundStyle(.white).padding(.horizontal, w * 0.08).frame(width: w, height: h)
    }
}

/// Same math as Ambient, in Panel.kt.
struct Ambient: View {
    @EnvironmentObject var store: DeckStore
    let waves: Bool, colors: [Color]
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still || !store.animating)) { tl in
            Canvas { ctx, s in
                let t = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
                for i in 0..<4 {
                    let c = colors[i % colors.count], n = Double(i)
                    if waves {
                        var p = Path()
                        p.move(to: CGPoint(x: 0, y: s.height))
                        for j in 0...48 {
                            let x = Double(j) / 48
                            let angle: Double = x * 2 * Double.pi * (1 + 0.3 * n) + t * (0.5 + 0.15 * n) + n
                            let y: Double = 0.42 + 0.13 * n + 0.12 * sin(angle)
                            p.addLine(to: CGPoint(x: x * s.width, y: s.height * y))
                        }
                        p.addLine(to: CGPoint(x: s.width, y: s.height))
                        p.closeSubpath()
                        ctx.fill(p, with: .color(c.opacity(0.28)))
                    } else {
                        let ox: Double = 0.5 + 0.45 * sin(t * 0.21 * (1 + n * 0.17) + n * 1.9)
                        let oy: Double = 0.5 + 0.4 * cos(t * 0.17 * (1 + n * 0.23) + n * 2.3)
                        let o = CGPoint(x: s.width * ox, y: s.height * oy)
                        let r = max(s.width, s.height) * 0.38
                        ctx.fill(Path(ellipseIn: CGRect(x: o.x - r, y: o.y - r, width: r * 2, height: r * 2)),
                                 with: .radialGradient(Gradient(colors: [c.opacity(0.5), c.opacity(0)]), center: o, startRadius: 0, endRadius: r))
                    }
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct LoopingVideo: NSViewRepresentable {
    let url: URL
    var playing = true
    final class V: NSView {
        let layerView = AVPlayerLayer(), player = AVQueuePlayer()
        var looper: AVPlayerLooper?
        init(_ url: URL) {
            super.init(frame: .zero)
            wantsLayer = true
            layerView.player = player
            layerView.videoGravity = .resizeAspectFill
            layer?.addSublayer(layerView)
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            player.play()
        }
        required init?(coder: NSCoder) { nil }
        override func layout() { super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true); layerView.frame = bounds; CATransaction.commit() }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> V { V(url) }
    func updateNSView(_ v: V, context: Context) { if playing { v.player.play() } else { v.player.pause() } }
    static func dismantleNSView(_ v: V, coordinator: ()) { v.player.pause(); v.looper?.disableLooping() }
}

/// Strip in the preview: click to customize, drag the divider to resize.
struct PanelPreview: View {
    @EnvironmentObject var store: DeckStore
    let panel: DeckPanel, frame: CGRect, area: CGSize
    @State private var dragging = false
    @State private var over = false

    var body: some View {
        let m = min(area.width, area.height) * 0.025
        PanelTile(panel: panel, vibe: Vibe.named(store.editing.vibe), size: CGSize(width: max(10, frame.width - 2 * m), height: max(10, frame.height - 2 * m)))
            .overlay { if store.panelSelected || over { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white, lineWidth: 2).padding(-4) } }
            .contentShape(Rectangle())
            .onTapGesture { store.selectPanel() }
            .onDrop(of: [.plainText, .url, .fileURL], isTargeted: $over, perform: drop)
            .accessibilityElement(children: .ignore).accessibilityLabel(L("Digital strip, {0}% of the screen", Int(panel.share * 100))).accessibilityAddTraits(.isButton)
            .accessibilityAction { store.selectPanel() }
            .position(x: frame.midX, y: frame.midY)
        divider
    }

    private var divider: some View {
        let row = panel.side.isRow
        let at = CGPoint(x: panel.side == .left ? frame.maxX : panel.side == .right ? frame.minX : frame.midX, y: panel.side == .top ? frame.maxY : panel.side == .bottom ? frame.minY : frame.midY)
        return ZStack {
            Color.clear
            Capsule().fill(.white.opacity(dragging ? 1 : 0.55)).frame(width: row ? 54 : 5, height: row ? 5 : 54)
            if dragging {
                Text(L("Strip {0}%  ·  Keys {1}%", Int((panel.share * 100).rounded()), Int(((1 - panel.share) * 100).rounded()))).font(.callout.weight(.medium)).monospacedDigit()
                    .padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(.black.opacity(0.85))).fixedSize()
            }
        }
        .frame(width: row ? frame.width : 18, height: row ? 18 : frame.height)
        .contentShape(Rectangle())
        .onHover { h in if h { (row ? NSCursor.resizeUpDown : .resizeLeftRight).push() } else { NSCursor.pop() } }
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("deck")).onChanged { g in
            dragging = true
            let s = panel.share(x: g.location.x / area.width, y: g.location.y / area.height)
            store.updatePanel(coalesce: true) { $0.share = s }
        }.onEnded { _ in dragging = false })
        .help(L("Drag to split the screen between the strip and the keys"))
        .position(at)
    }

    private func drop(_ ps: [NSItemProvider]) -> Bool {
        guard let p = ps.first, p.canLoadObject(ofClass: NSString.self) else { return false }
        _ = p.loadObject(ofClass: NSString.self) { s, _ in
            guard let s = s as? String else { return }
            Task { @MainActor in if case .action(let a) = DragPayload.read(s) { store.addToPanel(a) } }
        }
        return true
    }
}

struct PanelInspector: View {
    @EnvironmentObject var store: DeckStore
    private static var choices: [(name: String, items: [CatalogItem])] { Catalog.groups.compactMap { g in
        let i = g.items.filter { DeckPanel.accepts($0.action) && !$0.action.isEmptyToggle }
        return i.isEmpty ? nil : (g.name, i)
    } }

    var body: some View {
        if let p = store.panel(store.editing) {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text(store.strip == nil ? L("Profile strip") : L("Digital strip")).font(.title3.weight(.semibold))
                    Spacer()
                    Button(L("Hide")) { store.showPanel(false) }.help(L("Removes the strip from this profile. Your collection stays saved."))
                }
                if let s = store.strip { StripFields(strip: s) }
                Field(L("Screen space")) {
                    HStack { Text(L("Strip {0}", pct(p.share))); Spacer(); Text(L("Keys {0}", pct(1 - p.share))) }.monospacedDigit().fontWeight(.medium)
                    Slider(value: Binding(get: { p.share }, set: { v in store.updatePanel(coalesce: true) { $0.share = DeckPanel.clamp(v) } }), in: DeckPanel.range).labelsHidden().accessibilityLabel(L("Strip size"))
                    Picker(L("Size"), selection: Binding(get: { p.share }, set: { v in store.updatePanel { $0.share = v } })) {
                        ForEach(DeckPanel.presets, id: \.share) { Text($0.name).tag($0.share) }
                    }.pickerStyle(.segmented).labelsHidden()
                    Text(L("You can also drag the divider in the preview.")).font(.caption).foregroundStyle(.secondary)
                    FitButton()
                }
                Field(L("Position")) {
                    Picker(L("Position"), selection: Binding(get: { p.side }, set: { v in store.updatePanel { $0.side = v } })) { ForEach(PanelSide.allCases, id: \.self) { Text($0.name).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                }
                Field(L("Background")) {
                    Picker(L("Background"), selection: Binding(get: { p.background }, set: { v in store.updatePanel { $0.background = v } })) { ForEach(PanelBackground.allCases, id: \.self) { Text($0.name).tag($0) } }.labelsHidden()
                    if p.background == .video {
                        HStack {
                            Text(p.mediaName ?? L("Nothing chosen")).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            if store.importing { ProgressView().controlSize(.small) } else { Button(L("Choose…")) { pick() } }
                        }
                        Text(L("Loops without sound, up to 30 seconds.")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Field(L("Items")) {
                    ForEach(Array(p.items.enumerated()), id: \.element.id) { i, k in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                GlyphView(name: k.action.glyph, size: 16)
                                TextField(store.title(k), text: Binding(get: { k.title }, set: { v in store.updatePanel(coalesce: true) { q in if let n = q.items.firstIndex(where: { $0.id == k.id }) { q.items[n].title = v } } })).textFieldStyle(.plain).accessibilityLabel(L("Item name"))
                                small(L("Move up"), "left", 90) { store.updatePanel { $0.items.swapAt(i, i - 1) } }.disabled(i == 0)
                                small(L("Remove {0}", store.title(k)), "cross", 0) { store.updatePanel { $0.items.removeAll { $0.id == k.id } } }
                            }
                            if k.action.panelOptions {
                                ActionEditor(action: Binding(get: { k.action }, set: { v in store.updatePanel(coalesce: true) { q in if let n = q.items.firstIndex(where: { $0.id == k.id }) { q.items[n].action = v } } }))
                            }
                        }.padding(10).background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.5)))
                    }
                    if p.items.count < DeckPanel.maxItems { ActionMenu(label: L("Add item"), groups: Self.choices) { store.addToPanel($0) } }
                    Text(L("Drag meters from the list on the left to the strip. On the phone, slide your finger on a volume item to adjust it.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if store.library.profiles.count > 1 {
                    Divider()
                    Button(store.strip == nil ? L("Use this strip in all profiles") : L("Show at this size in all profiles")) { store.copyPanelToAll() }
                }
            }
        }
    }

    private func pct(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
    private func small(_ label: String, _ g: String, _ deg: Double, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { GlyphView(name: g, size: 14).rotationEffect(.degrees(deg)).frame(width: 22, height: 22).contentShape(Rectangle()) }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
    private func pick() {
        let o = NSOpenPanel(); o.allowedContentTypes = [.movie, .gif]
        if o.runModal() == .OK, let u = o.url { store.importMedia(u) }
    }
}

/// Suggests the grid that leaves the keys closest to square in the remaining space.
struct FitButton: View {
    @EnvironmentObject var store: DeckStore
    var body: some View {
        let p = store.editing, best = store.bestCols
        if best != p.cols, best * p.rows >= (p.pages.map(\.keys.count).max() ?? 0) {
            Button(L("Fit keys to the space ({0}×{1})", best, p.rows)) { store.resizeGrid(cols: best, rows: p.rows) }
        }
    }
}

private extension DeckAction {
    var isEmptyToggle: Bool { if case .toggle = self { true } else { false } }
    var panelOptions: Bool { switch self { case .monitor, .clock, .counter, .fader, .media, .system, .obs, .nowPlaying: false; default: true } }
}

/// Name and apps of a collection strip.
struct StripFields: View {
    @EnvironmentObject var store: DeckStore
    let strip: DeckStrip
    var body: some View {
        Field(L("Name")) {
            TextField(L("Name"), text: Binding(get: { strip.name }, set: { v in store.updateStrip { $0.name = v } })).textFieldStyle(.roundedBorder)
        }
        Field(L("Appears automatically with")) {
            ForEach(strip.apps.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }, id: \.self) { id in
                if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 22, height: 22)
                        Text(FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: ""))
                        Spacer()
                        Button(L("Remove")) { store.updateStrip { $0.apps.removeAll { $0 == id } } }.buttonStyle(.link)
                    }
                }
            }
            Button(L("Link App…")) {
                let o = NSOpenPanel(); o.allowedContentTypes = [.application]; o.directoryURL = URL(fileURLWithPath: "/Applications")
                if o.runModal() == .OK, let u = o.url, let id = Bundle(url: u)?.bundleIdentifier, !strip.apps.contains(id) { store.updateStrip { $0.apps.append(id) } }
            }
            Toggle(L("Change the strip with the app in use"), isOn: Binding(get: { store.library.autoStrips != false }, set: { v in store.mutate { $0.autoStrips = v } }))
        }
        Button(L("Delete from Collection"), role: .destructive) { store.removeStrip() }
    }
}

/// Strip collection, right below the preview.
struct StripBar: View {
    @EnvironmentObject var store: DeckStore
    var body: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    chip(nil, L("From profile"), "grid")
                    ForEach(store.library.strips ?? []) { chip($0.id, $0.name, $0.glyph, $0.apps) }
                }.padding(.horizontal, 2)
            }.fixedSize(horizontal: false, vertical: true)
            Menu {
                Button(L("Blank")) { store.addStrip(DeckStrip(name: L("New strip"))) }
                Section(L("Ready-made")) { ForEach(DeckStrip.ready, id: \.name) { s in Button(s.name) { store.addStrip(s) } } }
            } label: { GlyphView(name: "plus", size: 16).frame(width: 32, height: 30) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help(L("New strip")).accessibilityLabel(L("New strip"))
        }.frame(maxWidth: 760)
    }

    private func chip(_ id: UUID?, _ name: String, _ glyph: String, _ apps: [String] = []) -> some View {
        let on = store.stripID == id
        let icon = apps.lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first.map { NSWorkspace.shared.icon(forFile: $0.path) }
        return Button { store.selectStrip(id) } label: {
            HStack(spacing: 6) {
                if let icon { Image(nsImage: icon).resizable().interpolation(.high).frame(width: 21, height: 21) } else { GlyphView(name: glyph, size: 17) }
                if on { Text(name).fontWeight(.medium).fixedSize() }
            }
                .padding(.horizontal, 9).frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 9).fill(on ? AnyShapeStyle(.tint.opacity(0.35)) : AnyShapeStyle(.quaternary.opacity(0.5))))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(L("Strip: {0}", name)).accessibilityLabel(L("Strip: {0}", name)).accessibilityAddTraits(on ? .isSelected : [])
    }
}
