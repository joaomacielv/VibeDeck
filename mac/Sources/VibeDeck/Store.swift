import AppKit
import CryptoKit
import SwiftUI

/// Live state of a key (clock, meter, mute…).
struct LiveValue: Equatable {
    var text: String?
    var detail: String?
    var level: Double?
    var graph: [Double]?
    var bars = false
    var on = false
    var alert = false

    var json: [String: Any] {
        var o: [String: Any] = ["on": on, "alert": alert]
        if let text { o["text"] = text }
        if let detail { o["detail"] = detail }
        if let graph { o["graph"] = graph.map { Int(($0 * 100).rounded()) }; o["bars"] = bars }
        if let level { o["level"] = (level * 100).rounded() / 100 }
        return o
    }
}

final class DeckStore: ObservableObject {
    static let shared = DeckStore()

    @Published private(set) var library: DeckLibrary
    /// Profile open in the editor.
    @Published private(set) var editingID: UUID
    /// Profile on the phone (may change on its own with the app in use).
    @Published private(set) var activeID: UUID
    @Published var pageID: UUID
    @Published var selected: Int? { didSet { if selected != nil { panelSelected = false } } }
    @Published var panelSelected = false
    @Published private(set) var importing = false
    @Published private(set) var language = AppLanguage.choice
    /// Deck just created and not edited yet: the ready-made names can change language.
    private var fresh = false
    /// Only redraws the window when it can be seen; the phone gets the values either way.
    private(set) var live: [String: LiveValue] = [:] { willSet { if windowVisible { objectWillChange.send() } } }
    @Published private(set) var windowVisible = true
    /// Aurora, waves and the preview video only move while VibeDeck is in use. On the phone they never stop.
    @Published private(set) var animating = true
    /// Keys triggered just now, so the editor lights up together with the phone.
    @Published private(set) var flashes: [UUID: Date] = [:]
    @Published private(set) var lastError: String?
    @Published private(set) var axGranted = ActionRunner.accessibilityGranted
    @Published var showConnect = false { didSet { server.acceptsPairing = showConnect } }

    let server: DeckServer
    private let folder: URL
    private let imageFolder: URL
    private var manualID: UUID
    private var undoStack: [DeckLibrary] = [], redoStack: [DeckLibrary] = []
    private var lastEdit = Date.distantPast
    private var saveTask: Task<Void, Never>?
    private var ticker: Timer?
    private var timers: [UUID: DeckTimer] = [:]
    private var counters: [UUID: Int] = [:]
    private var appIconCache: [String: String] = [:]
    private var tintCache: [String: String] = [:]
    private var toggled: Set<UUID> = []
    private var sounds: [UUID: NSSound] = [:]
    /// Screen ratio of the last connected phone (longer side ÷ shorter side).
    @Published private(set) var phoneRatio = UserDefaults.standard.object(forKey: "phoneRatio") as? Double ?? 16.0 / 9
    private var faderEcho: [UUID: Date] = [:]

    private struct DeckTimer { var remaining: Double; var runningSince: Date?; var alertUntil: Date? }

    init(folder: URL? = nil) {
        let f = folder ?? URL.applicationSupportDirectory.appending(path: "VibeDeck")
        self.folder = f
        imageFolder = f.appending(path: "images")
        try? FileManager.default.createDirectory(at: imageFolder, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: f.path)
        let file = f.appending(path: "deck.json")
        var lib = DeckLibrary.starter
        fresh = !FileManager.default.fileExists(atPath: file.path)
        if let d = try? Data(contentsOf: file) {
            if let l = try? JSONDecoder().decode(DeckLibrary.self, from: d), !l.profiles.isEmpty { lib = l } else {
                // Never overwrites a file we could not read.
                try? FileManager.default.moveItem(at: file, to: f.appending(path: "deck-unreadable-\(Int(Date.now.timeIntervalSince1970)).json"))
            }
        }
        // Whoever has no collection yet starts with the ready-made strips.
        if lib.strips == nil { lib.strips = DeckStrip.ready }
        library = lib
        let p = lib.profiles[0]
        editingID = p.id
        activeID = p.id
        manualID = p.id
        pageID = p.mainPages.first?.id ?? p.pages[0].id
        server = DeckServer(folder: f)
        server.onReady = { [unowned self] c in
            if let r = c.ratio, r != phoneRatio { phoneRatio = r; UserDefaults.standard.set(r, forKey: "phoneRatio") }
            sendDeck(to: c)
            offerUpdate(c)
        }
        server.onMessage = { [unowned self] c, m in receive(c, m) }
    }

    func setLanguage(_ l: AppLanguage) {
        AppLanguage.choose(l)
        language = l
        if fresh, !canUndo {
            library = .starter
            library.strips = DeckStrip.ready
            fresh = false
            changed()
        } else { broadcastDeck() }
    }

    func start() {
        save()
        server.start()
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { self.tick() } }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
            let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { self.frontAppChanged(id) }
        }
        for n in [NSApplication.didChangeOcclusionStateNotification, NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    let v = NSApp.occlusionState.contains(.visible), a = v && NSApp.isActive
                    if v != self.windowVisible { self.windowVisible = v }
                    if a != self.animating { self.animating = a }
                }
            }
        }
        OBSClient.shared.onChange = { [unowned self] in refreshLive(); broadcastDeck() }
        NowPlaying.shared.onChange = { [unowned self] in refreshLive(); if trackShown { broadcastDeck() } }
        NowPlaying.shared.wanted = { [unowned self] in trackShown }
        NowPlaying.shared.saveArt = { [unowned self] in saveArt($0) }
        NowPlaying.shared.start()
        NowPlaying.shared.refresh()
        tick()
    }

    private var trackShown: Bool { ((panel(active)?.items ?? []) + active.pages.flatMap { $0.keys.values }).contains { $0.action == .nowPlaying } }

    // MARK: Reading

    var editing: DeckProfile { library.profiles.first { $0.id == editingID } ?? library.profiles[0] }
    var active: DeckProfile { library.profiles.first { $0.id == activeID } ?? library.profiles[0] }
    var page: DeckPage { editing.page(pageID) ?? editing.mainPages[0] }
    var selectedKey: DeckKey? { selected.flatMap { page.keys[$0] } }

    private var allActions: [DeckAction] { allKeys.map(\.action) }
    private var allKeys: [DeckKey] { library.profiles.flatMap(\.allKeys) + (library.strips ?? []).flatMap(\.items) }
    private var meters: Set<MonitorKind> { Set(allActions.compactMap { if case .monitor(let k) = $0 { k } else { nil } }) }

    @Published private(set) var disks: [DiskInfo] = []
    private var disksAt = Date.distantPast, scanning = false
    func scanDisks() {
        guard !scanning else { return }
        scanning = true
        disksAt = .now
        Task {
            let d = await Task.detached(priority: .utility) { DiskInfo.scan() }.value
            scanning = false
            if d != disks { disks = d; refreshLive(); broadcastDeck() }
        }
    }

    private var usesOBS: Bool {
        allKeys.contains { k in
            [k.action, k.hold, k.double].contains { if case .obs = $0 { true } else if case .obsScene = $0 { true } else { false } }
        }
    }

    /// The real scene name appears when OBS connects.
    func title(_ k: DeckKey) -> String {
        if k.title.isEmpty, case .obsScene(let n, let i) = k.action, let s = OBSClient.shared.sceneName(n, i) { return s }
        if k.title.isEmpty, case .disk(let p) = k.action, let d = disks.first(where: { $0.path == p }) { return d.name }
        return k.displayTitle
    }

    // MARK: Editing

    func mutate(coalesce: Bool = false, _ change: (inout DeckLibrary) -> Void) {
        var next = library
        change(&next)
        guard next != library else { return }
        if !(coalesce && Date.now.timeIntervalSince(lastEdit) < 1) {
            undoStack.append(library)
            if undoStack.count > 80 { undoStack.removeFirst() }
        }
        redoStack = []
        lastEdit = coalesce ? .now : .distantPast
        library = next
        changed()
    }

    func updateProfile(coalesce: Bool = false, _ change: (inout DeckProfile) -> Void) {
        mutate(coalesce: coalesce) { lib in
            if let i = lib.profiles.firstIndex(where: { $0.id == editingID }) { change(&lib.profiles[i]) }
        }
    }

    func updatePage(coalesce: Bool = false, _ change: (inout DeckPage) -> Void) {
        let id = page.id
        updateProfile(coalesce: coalesce) { p in
            if let i = p.pages.firstIndex(where: { $0.id == id }) { change(&p.pages[i]) }
        }
    }

    func updateKey(coalesce: Bool = true, _ change: (inout DeckKey) -> Void) {
        guard let s = selected else { return }
        updatePage(coalesce: coalesce) { p in if var k = p.keys[s] { change(&k); p.keys[s] = k } }
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    func undo() { travel(&undoStack, &redoStack) }
    func redo() { travel(&redoStack, &undoStack) }
    private func travel(_ from: inout [DeckLibrary], _ to: inout [DeckLibrary]) {
        guard let l = from.popLast() else { return }
        to.append(library)
        library = l
        lastEdit = .distantPast
        changed()
    }

    private func changed() {
        if !library.profiles.contains(where: { $0.id == editingID }) { editingID = library.profiles[0].id }
        if !library.profiles.contains(where: { $0.id == activeID }) { activeID = editingID }
        if !library.profiles.contains(where: { $0.id == manualID }) { manualID = editingID }
        if stripID != nil, strip == nil { stripID = nil }
        if manualStrip != nil, library.strip(manualStrip) == nil { manualStrip = nil }
        if editing.page(pageID) == nil { pageID = editing.mainPages[0].id }
        if let s = selected, s >= editing.rows * editing.cols { selected = nil }
        saveTask?.cancel()
        saveTask = Task { try? await Task.sleep(for: .milliseconds(400)); if !Task.isCancelled { save() } }
        refreshLive()
        broadcastDeck()
    }

    func save() {
        guard let d = try? JSONEncoder().encode(library) else { return }
        do { try d.write(to: folder.appending(path: "deck.json"), options: .atomic) } catch { lastError = L("Couldn’t save: {0}", error.localizedDescription) }
    }

    func place(_ action: DeckAction, at slot: Int) {
        if case .folder = action { return addFolder(at: slot) }
        updatePage { $0.keys[slot] = DeckKey(action: action) }
        selected = slot
    }

    func addFolder(at slot: Int) {
        let f = DeckPage(name: L("Folder"), isFolder: true, keys: [0: DeckKey(action: .back)])
        let id = page.id
        updateProfile { p in
            p.pages.append(f)
            if let i = p.pages.firstIndex(where: { $0.id == id }) { p.pages[i].keys[slot] = DeckKey(title: L("Folder"), action: .folder(f.id)) }
        }
        selected = slot
    }

    func swapKeys(_ a: Int, _ b: Int) {
        guard a != b else { return }
        updatePage { p in let t = p.keys[a]; p.keys[a] = p.keys[b]; p.keys[b] = t }
        selected = b
    }

    func removeKey(_ slot: Int) { updatePage { $0.keys[slot] = nil } }

    func duplicateKey(_ slot: Int) {
        guard var k = page.keys[slot], let free = (0..<editing.rows * editing.cols).first(where: { page.keys[$0] == nil }) else { NSSound.beep(); return }
        k.id = UUID()
        updatePage { $0.keys[free] = k }
        selected = free
    }

    // MARK: Digital strip

    /// Collection strip on screen; nil is the profile's own strip.
    @Published private(set) var stripID: UUID?
    private var manualStrip: UUID?
    var strip: DeckStrip? { library.strip(stripID) }
    func panel(_ p: DeckProfile) -> DeckPanel? { p.activePanel?.showing(strip) }

    private func setStrip(_ id: UUID?) {
        guard id != stripID else { return }
        stripID = id
        refreshLive()
        broadcastDeck()
        NowPlaying.shared.refresh()
    }

    func selectStrip(_ id: UUID?) {
        manualStrip = id
        setStrip(id)
        if editing.activePanel == nil { showPanel(true) } else { selectPanel() }
    }

    func updateStrip(_ change: (inout DeckStrip) -> Void) {
        guard let id = stripID else { return }
        mutate(coalesce: true) { l in if let i = l.strips?.firstIndex(where: { $0.id == id }) { change(&l.strips![i]) } }
    }

    func addStrip(_ model: DeckStrip) {
        var m = model
        m.id = UUID()
        for i in m.items.indices { m.items[i].id = UUID() }
        mutate { $0.strips = ($0.strips ?? []) + [m] }
        selectStrip(m.id)
    }

    func removeStrip() {
        guard let id = stripID else { return }
        mutate { $0.strips?.removeAll { $0.id == id } }
    }

    /// Swiping on the strip, on the phone, goes through the profile's strip and the whole collection.
    private func cycleStrip(_ d: Int) {
        let all: [UUID?] = [nil] + (library.strips ?? []).map(\.id)
        guard all.count > 1, let i = all.firstIndex(of: stripID) else { return }
        manualStrip = all[(i + (d > 0 ? 1 : all.count - 1)) % all.count]
        setStrip(manualStrip)
    }

    private var artFiles: [String] = []
    /// Keeps only the latest covers; never deletes an image used by a key.
    private func saveArt(_ img: NSImage) -> String? {
        guard let h = importImage(img) else { return nil }
        artFiles.removeAll { $0 == h }
        artFiles.append(h)
        if artFiles.count > 5 {
            let old = artFiles.removeFirst()
            if !allKeys.contains(where: { $0.icon == .image(old) }) { try? FileManager.default.removeItem(at: imageURL(old)) }
        }
        return h
    }

    func updatePanel(coalesce: Bool = false, _ change: (inout DeckPanel) -> Void) {
        mutate(coalesce: coalesce) { $0.updatePanel(profile: editingID, strip: stripID, change) }
    }

    func showPanel(_ on: Bool) {
        updateProfile { p in if p.panel == nil { p.panel = DeckPanel() }; p.panel?.on = on }
        if on { selectPanel() } else { panelSelected = false }
    }

    func selectPanel() { selected = nil; panelSelected = true }

    func addToPanel(_ a: DeckAction) {
        guard DeckPanel.accepts(a), let n = panel(editing)?.items.count, n < DeckPanel.maxItems else { NSSound.beep(); return }
        updatePanel { $0.items.append(DeckKey(action: a)) }
        selectPanel()
    }

    func copyPanelToAll() {
        guard let p = editing.panel else { return }
        mutate { lib in
            for i in lib.profiles.indices where lib.profiles[i].id != editingID {
                var q = p
                // With a collection strip on screen, only size and position are copied.
                if stripID != nil, let own = lib.profiles[i].panel { (q.items, q.background, q.media, q.mediaName) = (own.items, own.background, own.media, own.mediaName) }
                for n in q.items.indices { q.items[n].id = UUID() }
                lib.profiles[i].panel = q
            }
        }
    }

    func mediaURL(_ hash: String) -> URL { mediaFolder.appending(path: hash + ".mp4") }
    private var mediaFolder: URL { folder.appending(path: "media") }

    func importMedia(_ url: URL) {
        importing = true
        let id = editingID, strip = stripID, dest = mediaFolder
        Task {
            do {
                let h = try await Task.detached { try await MediaImport.convert(url, into: dest) }.value
                mutate { $0.updatePanel(profile: id, strip: strip) { ($0.media, $0.mediaName, $0.background) = (h, url.lastPathComponent, .video) } }
            } catch { lastError = L("Video: {0}", error.localizedDescription) }
            importing = false
        }
    }

    // MARK: Screen

    /// Relative screen size in the position the profile is edited in.
    func screen(_ p: DeckProfile, portrait: Bool) -> CGSize {
        let long = phoneRatio, f = DeckLayout.footer(portrait ? .port : .land)
        return portrait ? CGSize(width: 1, height: long * (1 - f)) : CGSize(width: long, height: 1 - f)
    }

    var bestCols: Int {
        let g = PanelSplit(size: screen(editing, portrait: library.posture(editing) == .port), panel: editing.panel).grid
        return DeckLayout.bestCols(rows: editing.rows, ratio: g.width / g.height * (1 - DeckLayout.footer))
    }

    func setOrientation(_ o: Posture) { mutate { $0.setOrientation(o) } }

    /// Keeps each key's row and column; those that would fall outside go to free slots.
    func resizeGrid(cols: Int, rows: Int) {
        updateProfile { p in
            for i in p.pages.indices {
                var next: [Int: DeckKey] = [:], spare: [DeckKey] = []
                for (s, k) in p.pages[i].keys.sorted(by: { $0.key < $1.key }) {
                    let r = s / p.cols, c = s % p.cols
                    if s < p.rows * p.cols, r < rows, c < cols { next[r * cols + c] = k } else { spare.append(k) }
                }
                var hidden = rows * cols
                for k in spare {
                    if let f = (0..<rows * cols).first(where: { next[$0] == nil }) { next[f] = k } else { next[hidden] = k; hidden += 1 }
                }
                p.pages[i].keys = next
            }
            p.cols = cols
            p.rows = rows
        }
    }

    func addPage() {
        let p = DeckPage()
        updateProfile { $0.pages.append(p) }
        openPage(p.id)
    }

    func removePage(_ id: UUID) {
        guard let p = editing.page(id), p.isFolder || editing.mainPages.count > 1 else { return }
        updateProfile { $0.pages.removeAll { $0.id == id } }
    }

    func openPage(_ id: UUID) {
        pageID = id
        selected = nil
        // The phone follows what you are editing.
        if editingID == activeID { for c in server.clients { c.pageID = id; sendDeck(to: c) } }
    }

    func selectProfile(_ id: UUID) {
        panelSelected = false
        editingID = id
        manualID = id
        pageID = editing.mainPages[0].id
        selected = nil
        activate(id)
    }

    func addProfile(_ model: DeckProfile? = nil) {
        let n = library.profiles.count
        var p = model ?? DeckProfile(name: L("Profile {0}", n + 1), vibe: Vibe.all[n % Vibe.all.count].id)
        if library.orientation == .port, p.cols > p.rows { DeckLibrary.turn(&p) }
        mutate { $0.profiles.append(p) }
        selectProfile(p.id)
    }

    func duplicateProfile(_ id: UUID) {
        guard var p = library.profiles.first(where: { $0.id == id }) else { return }
        p.id = UUID()
        p.name = L("{0} copy", p.name)
        p.linkedApps = []
        for i in p.pages.indices { for s in p.pages[i].keys.keys { p.pages[i].keys[s]?.id = UUID() } }
        for i in p.panel?.items.indices ?? 0..<0 { p.panel?.items[i].id = UUID() }
        mutate { $0.profiles.append(p) }
        selectProfile(p.id)
    }

    func removeProfile(_ id: UUID) {
        guard library.profiles.count > 1 else { return }
        mutate { $0.profiles.removeAll { $0.id == id } }
        selectProfile(editingID)
    }

    private func activate(_ id: UUID) {
        guard activeID != id else { return }
        activeID = id
        for c in server.clients { c.pageID = nil }
        refreshLive()
        broadcastDeck()
    }

    func frontAppChanged(_ bundle: String?) {
        guard let bundle, bundle != Bundle.main.bundleIdentifier else { return }
        // Strip first, so the phone gets everything in a single send when the profile changes too.
        let auto = library.autoStrips == false ? nil : library.strips?.first { $0.apps.contains(bundle) }?.id
        let before = activeID, next = auto ?? manualStrip, changed = next != stripID
        stripID = next
        defer { if changed { if activeID == before { refreshLive(); broadcastDeck() }; NowPlaying.shared.refresh() } }
        activate(library.profiles.first { $0.linkedApps.contains(bundle) }?.id ?? manualID)
    }

    // MARK: Images

    func importImage(_ source: NSImage, trim: Bool = false) -> String? {
        let side = 320.0
        let img = trim ? Self.trimmed(source) : source
        guard img.size.width > 0, img.size.height > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        let k = min(side / img.size.width, side / img.size.height)
        let s = NSSize(width: img.size.width * k, height: img.size.height * k)
        img.draw(in: NSRect(x: (side - s.width) / 2, y: (side - s.height) / 2, width: s.width, height: s.height))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
        let hash = SHA256.hash(data: png).prefix(16).map { String(format: "%02x", $0) }.joined()
        let url = imageURL(hash)
        if !FileManager.default.fileExists(atPath: url.path) { try? png.write(to: url) }
        return hash
    }

    /// App icons have a transparent margin; without it, they touch the edges of the key.
    static func trimmed(_ img: NSImage) -> NSImage {
        let n = 256
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return img }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
        NSGraphicsContext.restoreGraphicsState()
        guard let px = rep.bitmapData else { return img }
        var x0 = n, x1 = -1, y0 = n, y1 = -1
        // High threshold: ignores the shadow around the icon.
        for y in 0..<n { for x in 0..<n where px[y * rep.bytesPerRow + x * 4 + 3] > 200 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        guard x1 > x0, y1 > y0 else { return img }
        let k = img.size.width / Double(n), kh = img.size.height / Double(n)
        let crop = NSRect(x: Double(x0) * k, y: Double(n - 1 - y1) * kh, width: Double(x1 - x0 + 1) * k, height: Double(y1 - y0 + 1) * kh)
        return NSImage(size: crop.size, flipped: false) { r in img.draw(in: r, from: crop, operation: .copy, fraction: 1); return true }
    }

    private let images = NSCache<NSString, NSImage>()
    /// The file name comes from the content, so the stored image is never out of date.
    func image(_ hash: String) -> NSImage? {
        if let i = images.object(forKey: hash as NSString) { return i }
        guard let i = NSImage(contentsOf: imageURL(hash)) else { return nil }
        images.countLimit = 80
        images.setObject(i, forKey: hash as NSString)
        return i
    }
    func imageURL(_ hash: String) -> URL { imageFolder.appending(path: hash + ".png") }

    private func appIcon(_ path: String) -> String? {
        if let h = appIconCache[path] { return h }
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let h = importImage(NSWorkspace.shared.icon(forFile: URL(fileURLWithPath: path).resolvingSymlinksInPath().path), trim: true)
        appIconCache[path] = h
        return h
    }

    /// App icon: always whole and the same size, with the key tinted by its color.
    func appTint(_ k: DeckKey) -> String? {
        guard k.icon == .auto, case .openApp(let p) = k.action, let h = appIcon(p) else { return nil }
        if let t = tintCache[h] { return t }
        let t = NSImage(contentsOf: imageURL(h)).map(Self.tint) ?? "#8A8F98"
        tintCache[h] = t
        return t
    }

    /// Dominant color, giving more weight to vivid ones; a colorless icon becomes neutral gray.
    static func tint(_ img: NSImage) -> String {
        let n = 24
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return "#8A8F98" }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
        NSGraphicsContext.restoreGraphicsState()
        // Splits by hue: averaging opposite colors would give a muddy tone.
        var bins = [(w: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
        for y in 0..<n { for x in 0..<n {
            guard let c = rep.colorAt(x: x, y: y), c.alphaComponent > 0.5 else { continue }
            let w = c.saturationComponent * c.saturationComponent * c.brightnessComponent, i = min(11, Int(c.hueComponent * 12))
            bins[i].w += w; bins[i].r += w * c.redComponent; bins[i].g += w * c.greenComponent; bins[i].b += w * c.blueComponent
        } }
        guard let m = bins.max(by: { $0.w < $1.w }), m.w > 8 else { return "#8A8F98" }
        func hex(_ v: Double) -> String { String(format: "%02X", Int((min(1, v / m.w) * 255).rounded())) }
        return "#" + hex(m.r) + hex(m.g) + hex(m.b)
    }

    /// Resolves the automatic icon: apps use their own icon; a muted microphone changes its drawing.
    func resolvedIcon(_ k: DeckKey) -> KeyIcon {
        guard k.icon == .auto else { return k.icon }
        if case .openApp(let p) = k.action, let h = appIcon(p) { return .image(h) }
        if k.action == .nowPlaying, NowPlaying.shared.available, let h = NowPlaying.shared.art { return .image(h) }
        if case .system(.micMute) = k.action, live[k.id.uuidString]?.on == true { return .glyph("micoff") }
        if case .obs(.micMute) = k.action, live[k.id.uuidString]?.on == true { return .glyph("micoff") }
        return .glyph(k.action.glyph)
    }

    // MARK: Phone

    private func page(for c: DeckClient) -> DeckPage {
        if let id = c.pageID, let p = active.page(id) { return p }
        return active.mainPages[0]
    }

    private func broadcastDeck() { server.clients.forEach(sendDeck) }

    private func sendDeck(to c: DeckClient) {
        let prof = active, page = page(for: c), vibe = Vibe.named(prof.vibe)
        c.pageID = page.id
        c.lastState = [:]
        let main = prof.mainPages
        let flip = library.orientation == .auto && c.portrait && prof.cols > prof.rows
        var shown = prof
        if flip { DeckLibrary.turn(&shown) }
        let keys: [[String: Any]] = page.keys.filter { $0.key < prof.rows * prof.cols }.map { slot, k in
            describe(k, slot: slot, color: library.light(k, slot: slot, in: prof))
        }
        let posture = library.posture(prof)
        var strip: [String: Any] = [:]
        if let p = panel(shown), let f = PanelSplit(size: screen(shown, portrait: posture == .port || flip), panel: p).panel {
            strip = ["id": stripID?.uuidString ?? prof.id.uuidString, "name": self.strip?.name ?? "", "side": p.side.rawValue, "share": p.share, "bg": p.background.rawValue, "palette": vibe.keys, "cols": DeckPanel.columns(p.items.count, aspect: f.width / f.height),
                     "items": p.items.enumerated().map { i, k in
                         let auto = vibe.keys[i % vibe.keys.count]
                         return describe(k, slot: i, color: library.syncLights == true ? auto : k.color ?? auto)
                     }]
            if p.background == .video, let m = p.media { strip["media"] = m }
        }
        c.send(["t": "deck", "orientation": posture.rawValue, "panel": strip, "profile": prof.name, "pageId": page.id.uuidString, "folder": page.isFolder, "folderName": page.name,
                "page": main.firstIndex { $0.id == page.id } ?? 0, "pages": main.count, "rows": shown.rows, "cols": shown.cols,
                "base": vibe.base, "horizon": vibe.horizon, "rest": library.restMinutes, "haptics": library.haptics, "shape": (library.shape ?? .square).rawValue, "fillIcons": library.fillIcons == true, "keys": keys])
        sendState(to: c)
    }

    private func describe(_ k: DeckKey, slot: Int, color: String) -> [String: Any] {
        var o: [String: Any] = ["id": k.id.uuidString, "slot": slot, "title": k.showTitle ? title(k) : "",
                                "color": color, "kind": k.action.kind, "hold": hasHold(k), "double": k.action.kind == "button" && k.double != nil]
        if let t = appTint(k) { o["tint"] = t }
        switch resolvedIcon(k) {
        case .glyph(let g): o["glyph"] = Glyphs.path(g)
        case .emoji(let e): o["emoji"] = e
        case .image(let h): o["img"] = h
        case .auto: break
        }
        return o
    }

    private func hasHold(_ k: DeckKey) -> Bool {
        switch k.action {
        case .timer, .counter: true
        default: k.hold != nil
        }
    }

    private func sendState(to c: DeckClient) {
        var diff: [String: Any] = [:]
        for k in Array(page(for: c).keys.values) + (panel(active)?.items ?? []) {
            let id = k.id.uuidString
            guard let v = live[id], c.lastState[id] != v else { continue }
            c.lastState[id] = v
            diff[id] = v.json
        }
        if !diff.isEmpty { c.send(["t": "state", "keys": diff]) }
    }

    private func receive(_ c: DeckClient, _ m: [String: Any]) {
        let page = page(for: c)
        func key() -> DeckKey? { (m["id"] as? String).flatMap { id in (Array(page.keys.values) + (panel(active)?.items ?? [])).first { $0.id.uuidString == id } } }
        switch m["t"] as? String {
        case "tap": if let k = key() { trigger(k, hold: false, from: c) }
        case "hold": if let k = key() { trigger(k, hold: true, from: c) }
        case "double": if let k = key(), let a = k.double { trigger(k, hold: false, from: c, instead: a) }
        case "update": sendUpdate(c)
        case "fader":
            if let k = key(), case .fader(let t) = k.action, let v = m["v"] as? Double, v.isFinite {
                do { try ActionRunner.setFader(t, min(1, max(0, v))) } catch { report(k, error, to: c) }
                // While the finger drags, does not send the value back to the phone itself (avoids jitter).
                faderEcho[k.id] = .now
                refreshLive()
            }
        case "page":
            if let d = m["d"] as? Int { movePage(c, by: d) }
        case "back": goBack(c)
        case "strip":
            if let d = m["d"] as? Int { cycleStrip(d) }
        case "turn":
            if let p = m["portrait"] as? Bool, p != c.portrait { c.portrait = p; if library.orientation == .auto { sendDeck(to: c) } }
        case "media":
            // Only the video of the strip in use, in chunks over the encrypted connection.
            if let h = m["h"] as? String, h == panel(active)?.media, let d = try? Data(contentsOf: mediaURL(h)) {
                c.send(["t": "media", "h": h, "size": d.count])
                for i in stride(from: 0, to: d.count, by: 48_000) { c.send(["t": "mchunk", "h": h, "b": d[i..<min(i + 48_000, d.count)].base64EncodedString()]) }
            }
        case "img":
            if let h = m["h"] as? String, h.count == 32, h.allSatisfy(\.isHexDigit), let d = try? Data(contentsOf: imageURL(h)) {
                c.send(["t": "img", "h": h, "b": d.base64EncodedString()])
            }
        default: break
        }
    }

    // MARK: Android app update

    /// The APK that came inside this Mac app.
    private static let apkVersion = Bundle.main.object(forInfoDictionaryKey: "VDApkVersion") as? Int ?? 0

    private func offerUpdate(_ c: DeckClient) {
        if c.version < Self.apkVersion, APKServer.apk != nil { c.send(["t": "newversion"]) }
    }

    /// Goes in chunks over the authenticated connection; Android still checks the app's signature.
    private func sendUpdate(_ c: DeckClient) {
        guard c.version < Self.apkVersion, let u = APKServer.apk, let d = try? Data(contentsOf: u) else { return }
        c.send(["t": "apk", "size": d.count, "sha": DeckCrypto.sha256(d).base64EncodedString()])
        for i in stride(from: 0, to: d.count, by: 48_000) { c.send(["t": "chunk", "b": d[i..<min(i + 48_000, d.count)].base64EncodedString()]) }
    }

    private func movePage(_ c: DeckClient, by d: Int) {
        let main = active.mainPages
        guard !page(for: c).isFolder, let i = main.firstIndex(where: { $0.id == c.pageID }), main.indices.contains(i + d) else { return }
        c.pageID = main[i + d].id
        sendDeck(to: c)
    }

    private func goBack(_ c: DeckClient) {
        let here = page(for: c)
        guard here.isFolder else { return }
        // Back to the page that contains this folder.
        let parent = active.pages.first { $0.keys.values.contains { $0.action == .folder(here.id) } }
        c.pageID = parent?.id ?? active.mainPages[0].id
        sendDeck(to: c)
    }

    // MARK: Triggering

    func test(_ k: DeckKey) { trigger(k, hold: false, from: nil) }

    private func trigger(_ k: DeckKey, hold: Bool, from c: DeckClient?, instead: DeckAction? = nil) {
        if c != nil, let a = instead ?? (hold ? k.hold : k.action), !a.allowedWhileLocked, ActionRunner.screenLocked {
            return report(k, ActionError(L("Unlock your Mac first")), to: c)
        }
        flashes[k.id] = .now
        if hold {
            switch k.action {
            case .timer(let m): timers[k.id] = DeckTimer(remaining: Double(m * 60)); return refreshLive()
            case .counter: counters[k.id] = 0; return refreshLive()
            default: break
            }
        }
        guard let action = instead ?? (hold ? k.hold : k.action) else { return }
        perform(action, k, c)
    }

    private func perform(_ action: DeckAction, _ k: DeckKey, _ c: DeckClient?) {
        switch action {
        case .folder(let id): if let c, active.page(id) != nil { c.pageID = id; sendDeck(to: c) } else if c == nil, editing.page(id) != nil { openPage(id) }
        case .back: if let c { goBack(c) }
        case .nextPage: if let c { movePage(c, by: 1) }
        case .previousPage: if let c { movePage(c, by: -1) }
        case .profile(let id):
            guard library.profiles.contains(where: { $0.id == id }) else { return report(k, ActionError(L("Profile not found")), to: c) }
            manualID = id
            activate(id)
        case .timer(let m): toggleTimer(k.id, minutes: m)
        case .counter: counters[k.id, default: 0] += 1; refreshLive()
        case .toggle(let a, let b):
            // Flips before acting: the second tap always undoes the first.
            let wasOn = toggled.contains(k.id)
            if wasOn { toggled.remove(k.id) } else { toggled.insert(k.id) }
            refreshLive()
            perform(wasOn ? b : a, k, c)
        case .sound(let path):
            if let s = sounds.removeValue(forKey: k.id), s.isPlaying { s.stop(); return refreshLive() }
            guard let s = NSSound(contentsOfFile: path, byReference: true), s.play() else { return report(k, ActionError(L("Couldn’t play the file")), to: c) }
            sounds[k.id] = s
            refreshLive()
        case .clock, .monitor, .disk, .fader: break
        default:
            Task {
                do {
                    try await ActionRunner.run(action)
                    c?.send(["t": "ack", "id": k.id.uuidString, "ok": true])
                    lastError = nil
                } catch { report(k, error, to: c) }
                refreshLive()
            }
        }
    }

    private func report(_ k: DeckKey, _ e: Error, to c: DeckClient?) {
        lastError = "\(k.displayTitle): \(e.localizedDescription)"
        c?.send(["t": "ack", "id": k.id.uuidString, "ok": false, "msg": e.localizedDescription])
    }
    func dismissError() { lastError = nil }

    func toggleTimer(_ id: UUID, minutes: Int) {
        let full = Double(minutes * 60)
        var t = timers[id] ?? DeckTimer(remaining: full)
        if t.alertUntil != nil { t = DeckTimer(remaining: full) }
        else if let s = t.runningSince { t.remaining -= Date.now.timeIntervalSince(s); t.runningSince = nil }
        else { t.runningSince = .now }
        timers[id] = t
        refreshLive()
    }

    // MARK: Live state

    private func tick() {
        Vitals.sample()
        Vitals.record(meters)
        if Date.now.timeIntervalSince(disksAt) > 20, allActions.contains(where: { if case .disk = $0 { true } else { false } }) { scanDisks() }
        if usesOBS { OBSClient.shared.keepAlive() }
        let ax = ActionRunner.accessibilityGranted
        if ax != axGranted { axGranted = ax }
        refreshLive()
    }

    private func refreshLive() {
        var next: [String: LiveValue] = [:]
        let profiles = editingID == activeID ? [active] : [active, editing]
        // Only what is in use, plus running timers, which must ring at the end even off screen.
        let shown = profiles.flatMap(\.allKeys) + (strip?.items ?? [])
        let running = timers.isEmpty ? [] : allKeys.filter { timers[$0.id] != nil }
        for k in shown + running where next[k.id.uuidString] == nil {
            if let v = value(k) { next[k.id.uuidString] = v }
        }
        guard next != live else { return }
        let micFlipped = next.contains { id, v in live[id].map { $0.on != v.on } ?? false }
        live = next
        // The microphone icon depends on the state, so the whole deck is resent when it flips.
        if micFlipped { broadcastDeck() } else { server.clients.forEach(sendState) }
    }

    /// 12 or 24 hours, following the Mac's region. Without AM/PM, to fit the key.
    private static let clockFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") == true ? "h:mm" : "HH:mm"
        return f
    }()

    private func value(_ k: DeckKey) -> LiveValue? {
        func pct(_ v: Double) -> LiveValue { LiveValue(text: "\(Int((v * 100).rounded()))%", level: v) }
        switch k.action {
        case .clock: return LiveValue(text: Self.clockFormat.string(from: .now))
        case .monitor(let m):
            var v: LiveValue
            switch m {
            case .cpu: v = pct(Vitals.cpu); v.bars = true
            case .memory: v = pct(Vitals.memory); v.detail = DiskInfo.size(Vitals.memoryUsed / 1.073741824)
            case .gpu:
                guard let g = Vitals.gpu else { return LiveValue(text: "—") }
                v = pct(g.load); v.detail = DiskInfo.size(g.memory / 1.073741824); v.bars = true
            case .temperature:
                guard let t = Vitals.temperature else { return LiveValue(text: "—") }
                v = LiveValue(text: "\(Int(t.rounded()))°C", level: min(1, max(0, (t - 30) / 70)))
            case .battery:
                guard let b = Vitals.battery else { return LiveValue(text: "—") }
                v = pct(b.level); v.on = b.charging
                if b.charging { v.detail = L("plugged in") }
            }
            if library.plainMeters == true { v.detail = nil } else { v.graph = Vitals.history[m] ?? [] }
            return v
        case .disk(let p):
            guard let d = disks.first(where: { $0.path == p }) else { return LiveValue(text: "—", detail: disks.isEmpty ? nil : L("disconnected")) }
            var v = pct(d.used); v.detail = L("{0} free", DiskInfo.size(d.free)); return v
        case .nowPlaying:
            let n = NowPlaying.shared
            guard n.available else { return LiveValue(text: L("Nothing playing"), detail: L("Spotify or Music")) }
            return LiveValue(text: n.track, detail: n.artist, level: n.level.map { ($0 * 200).rounded() / 200 }, on: n.playing)
        case .counter: return LiveValue(text: "\(counters[k.id] ?? 0)")
        case .fader(let t):
            if let d = faderEcho[k.id], Date.now.timeIntervalSince(d) < 0.8 { return live[k.id.uuidString] ?? LiveValue(level: 0) }
            guard let l = Audio.level(input: t == .mic) else { return LiveValue(text: "—", level: 0) }
            return LiveValue(level: t == .volume && Audio.muted(input: false) ? 0 : Double(l))
        case .system(.micMute): return LiveValue(on: Audio.muted(input: true))
        case .media(.mute): return LiveValue(on: Audio.muted(input: false))
        case .obs(let c): return LiveValue(on: OBSClient.shared.active.contains(c))
        case .obsScene(let n, let i):
            let s = OBSClient.shared.sceneName(n, i)
            return LiveValue(on: s != nil && s == OBSClient.shared.scene)
        case .toggle: return LiveValue(on: toggled.contains(k.id))
        case .sound: return LiveValue(on: sounds[k.id]?.isPlaying == true)
        case .timer(let m):
            let full = Double(max(1, m) * 60)
            guard var t = timers[k.id] else { return LiveValue(text: Self.mmss(full), level: 1) }
            if let a = t.alertUntil {
                if a > .now { return LiveValue(text: L("Done!"), level: 1, on: true, alert: true) }
                timers[k.id] = nil
                return LiveValue(text: Self.mmss(full), level: 1)
            }
            let left = t.remaining - (t.runningSince.map { Date.now.timeIntervalSince($0) } ?? 0)
            if left <= 0 {
                t.alertUntil = .now + 30
                t.runningSince = nil
                timers[k.id] = t
                NSSound(named: "Glass")?.play()
                return LiveValue(text: L("Done!"), level: 1, on: true, alert: true)
            }
            return LiveValue(text: Self.mmss(left), level: min(1, left / full), on: t.runningSince != nil)
        default: return nil
        }
    }

    private static func mmss(_ s: Double) -> String { let n = Int(s.rounded(.up)); return String(format: "%02d:%02d", n / 60, n % 60) }
}
