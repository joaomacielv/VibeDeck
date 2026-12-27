import AVFoundation
import ImageIO
import CryptoKit
import Foundation
import Network
import SwiftUI
import Testing
@testable import VibeDeck

private func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }
private func hex(_ k: SymmetricKey) -> String { hex(k.withUnsafeBytes { Data($0) }) }

/// Vetores iguais aos de android/app/src/test: garantem que os dois lados falam a mesma língua.
@Test func cryptoVectors() throws {
    let th = DeckCrypto.transcript(commit: Data(repeating: 1, count: 32), mac: Data(repeating: 2, count: 65), phone: Data(repeating: 3, count: 65))
    let k = DeckCrypto.hkdf(Data(0..<32), th, "c2s")
    var ch = SealedChannel(send: k, recv: k)
    _ = try ch.seal(Data("um".utf8))
    let got = [hex(th), DeckCrypto.code(th), hex(k), hex(DeckCrypto.proof(Data(0..<32), "phone", th)), hex(try ch.seal(Data("dois".utf8)))]
    #expect(got == ["478394c99590c53539fbb479a93dec8849455fea71c5b6aa407122cf4a42d72f", "818196", "7e32c45db8931f1f563329539088779647bcee1da798d70b9d2500b986efd42f", "e71bc3892595bca9acf1904568d8dcc2d710b9cc6258d7833d6b418ca4b2db56", "654e1fd775bf0306dd895b131807f1c0d67cd57b"])
}

/// Simula o celular com as mesmas primitivas.
@Test func handshakeAgreesAndResistsAttacks() throws {
    typealias Key = P256.KeyAgreement.PrivateKey
    let mac = Key(), phone = Key(), eve = Key()
    let pub = phone.publicKey.x963Representation, commit = DeckCrypto.sha256(pub)
    let h = try #require(Handshake(key: mac, commit: commit, phone: pub))
    let ss = try DeckCrypto.agree(phone, mac.publicKey.x963Representation)
    #expect(ss == h.shared)

    // Trocar a chave depois do compromisso é recusado.
    #expect(Handshake(key: mac, commit: commit, phone: eve.publicKey.x963Representation) == nil)

    // Intermediário: cada lado vê um resumo diferente, então a prova de um não serve ao outro.
    let secret = h.newSecret
    let evePub = eve.publicKey.x963Representation
    let withEve = try #require(Handshake(key: mac, commit: DeckCrypto.sha256(evePub), phone: evePub))
    let phoneSees = DeckCrypto.transcript(commit: commit, mac: evePub, phone: pub)
    #expect(DeckCrypto.validProof(DeckCrypto.proof(secret, "phone", h.transcript), secret, "phone", h.transcript))
    #expect(!DeckCrypto.validProof(DeckCrypto.proof(secret, "phone", phoneSees), secret, "phone", withEve.transcript))
    #expect(!DeckCrypto.validProof(DeckCrypto.proof(secret, "phone", h.transcript), secret, "mac", h.transcript)) // reflexão

    // Quem rouba o segredo depois não abre a conversa gravada sem a chave descartável.
    var real = h.sessionChannel(secret)
    let recorded = try real.seal(Data("segredo".utf8))
    let k = DeckCrypto.hkdf(secret, h.transcript, "s2c")
    var thief = SealedChannel(send: k, recv: k)
    #expect(throws: (any Error).self) { try thief.open(recorded) }
}

@Test func onlyLocalAddresses() {
    func ok(_ s: String) -> Bool { LocalNetwork.allows(.hostPort(host: NWEndpoint.Host(s), port: 1)) }
    for a in ["127.0.0.1", "192.168.1.9", "10.1.2.3", "172.16.0.1", "::1", "fe80::1", "::ffff:192.168.0.2"] { #expect(ok(a), "\(a)") }
    for a in ["8.8.8.8", "172.32.0.1", "192.169.0.1", "2001:4860:4860::8888", "::ffff:8.8.8.8"] { #expect(!ok(a), "\(a)") }
}

@Test func lockedMacRefusesPowerfulActions() {
    for a: DeckAction in [.shell("ls"), .openApp(path: "/a"), .typeText("x"), .hotkey(code: 1, mods: 0, label: "A"), .shortcut("x"), .multi([ActionStep(action: .media(.next))])] { #expect(!a.allowedWhileLocked) }
    #expect(DeckAction.fader(.volume).allowedWhileLocked)
}

@Test func replayIsRejected() throws {
    let k = SymmetricKey(size: .bits256)
    var a = SealedChannel(send: k, recv: k), b = SealedChannel(send: k, recv: k)
    let m = try a.seal(Data("oi".utf8))
    #expect(try b.open(m) == Data("oi".utf8))
    #expect(throws: (any Error).self) { try b.open(m) }
}

@Test func everyGlyphFitsItsGrid() {
    for g in Glyphs.all {
        let b = SVGPath.parse(g.path).boundingRect
        #expect(!b.isEmpty && b.minX >= 1 && b.minY >= 1 && b.maxX <= 23 && b.maxY <= 23, "\(g.name): \(b)")
    }
}

@Test func urls() {
    #expect(ActionRunner.normalizedURL("exemplo.com")?.absoluteString == "https://exemplo.com")
    #expect(ActionRunner.normalizedURL("localhost:3000")?.absoluteString == "http://localhost:3000")
    #expect(ActionRunner.normalizedURL("mailto:a@b.c")?.scheme == "mailto")
    #expect(ActionRunner.normalizedURL("  ") == nil)
}

@Test func storeEditingUndoAndReload() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "vd-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let s = DeckStore(folder: dir)
    let before = s.library
    s.place(.counter, at: 3)
    #expect(s.page.keys[3]?.action == .counter)
    s.swapKeys(3, 0)
    #expect(s.page.keys[0]?.action == .counter)
    s.undo(); s.undo()
    #expect(s.library == before)
    s.redo()
    #expect(s.page.keys[3]?.action == .counter)
    s.addFolder(at: 5)
    if case .folder(let id) = s.page.keys[5]?.action { #expect(s.editing.page(id)?.keys[0]?.action == .back) } else { Issue.record("sem pasta") }
    s.save()
    #expect(DeckStore(folder: dir).library == s.library)
}

@Test func unreadableDeckIsKept() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "vd-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data("lixo".utf8).write(to: dir.appending(path: "deck.json"))
    _ = DeckStore(folder: dir)
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).contains { $0.hasPrefix("deck-ilegivel") })
}

@Test func shellReportsFailure() async throws {
    try await ActionRunner.run(.shell("true"))
    await #expect(throws: ActionError.self) { try await ActionRunner.run(.shell("echo ruim >&2; exit 3")) }
}

@Test func dragPayloadSurvivesBecomingURL() {
    for a: DeckAction in [.openURL(""), .fader(.volume), .timer(minutes: 25), .multi([])] {
        let s = DragPayload.action(a)
        #expect(DragPayload.read(s) == .action(a))
        #expect(URL(string: s).map(DragPayload.read) == .action(a))
    }
    #expect(DragPayload.read(URL(string: DragPayload.slot(7))!) == .slot(7))
    #expect(DragPayload.read(URL(string: "https://exemplo.com/a")!) == .action(.openURL("https://exemplo.com/a")))
    #expect(DragPayload.read(URL(fileURLWithPath: "/Applications/Safari.app")) == .action(.openApp(path: "/Applications/Safari.app")))
}

@Test func oldDeckFilesStillOpen() throws {
    let json = #"{"profiles":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"A","vibe":"mare","rows":3,"cols":5,"linkedApps":[],"pages":[]}],"restMinutes":5,"haptics":true}"#
    let lib = try JSONDecoder().decode(DeckLibrary.self, from: Data(json.utf8))
    #expect(lib.shape == nil && lib.profiles[0].vibe == "mare")
}

@Test func layoutsStayInsideTheScreen() {
    for shape in KeyShape.allCases { for (r, c) in [(3, 5), (4, 8), (1, 10), (6, 2)] { for ratio in [0.5, 16.0 / 9, 20.0 / 9] {
        let l = DeckLayout(width: 1000 * ratio, height: 1000, rows: r, cols: c, shape: shape)
        #expect(l.w > 0 && l.h > 0 && l.left >= 0 && l.top >= 0)
        if shape == .square { #expect(l.w == l.h) }
    } } }
}

@Test func toggleAlternates() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "vd-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let s = DeckStore(folder: dir)
    s.place(.toggle(.none, .none), at: 0)
    let k = try #require(s.page.keys[0])
    s.test(k); #expect(s.live[k.id.uuidString]?.on == true)
    s.test(k); #expect(s.live[k.id.uuidString]?.on == false)
}

@Test func obsConversation() async throws {
    #expect(OBSClient.auth(password: "senha", salt: "sal", challenge: "desafio") == "ciSSFQ3aQQTnX11BzqewjmKrO9htMbnV2ikpkFYOIhU=")
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    p.arguments = [URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "fake_obs.py").path]
    p.standardOutput = out
    try p.run()
    defer { p.terminate() }
    let port = String(decoding: out.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    let o = OBSClient()
    func until(_ ok: () -> Bool) async throws { for _ in 0..<100 where !ok() { try await Task.sleep(for: .milliseconds(30)) }; #expect(ok()) }
    o.connect(URL(string: "ws://127.0.0.1:\(port)")!)
    try await until { o.active.contains(.micMute) }
    #expect(o.scenes == ["Tela", "Fim"] && o.scene == "Tela")
    try await o.run(.record)
    try await until { o.active.contains(.record) }
    try await o.show(name: "", index: 1)
    try await until { o.scene == "Fim" }
    await #expect(throws: ActionError.self) { try await o.show(name: "", index: 7) }
    await #expect(throws: ActionError.self) { try await o.run(.saveReplay) }
}

@Test func trimRemovesTransparentMargin() {
    let img = NSImage(size: NSSize(width: 100, height: 100), flipped: false) { _ in NSColor.red.setFill(); NSRect(x: 20, y: 10, width: 60, height: 80).fill(); return true }
    let t = DeckStore.trimmed(img)
    #expect(abs(t.size.width - 60) < 2 && abs(t.size.height - 80) < 2)
}

@Test func syncedLightsKeepCustomColor() {
    var lib = DeckLibrary(profiles: [.zoom])
    let p = lib.profiles[0], k = p.pages[0].keys[14]!
    #expect(lib.light(k, slot: 14, in: p) == "#FF5A4F")
    lib.syncLights = true
    #expect(Vibe.named(p.vibe).keys.contains(lib.light(k, slot: 14, in: p)))
    lib.syncLights = false
    #expect(lib.light(k, slot: 14, in: p) == "#FF5A4F")
}

@Test func metersReadRealValues() {
    let disks = DiskInfo.scan()
    let mac = disks.first { $0.path == "/" }
    #expect(mac != nil && mac!.free > 0 && mac!.free < mac!.total && mac!.used > 0 && mac!.used < 1)
    #expect(Vitals.gpu.map { (0...1).contains($0.load) } ?? true)
    #expect(Vitals.temperature.map { (10...120).contains($0) } ?? true)
}

@Test func diskSizesReadLikeFinder() {
    #expect(DiskInfo.size(245.3e9) == "245 GB")
    #expect(DiskInfo.size(4.26e9) == "4,3 GB")
    #expect(DiskInfo.size(1.5e12) == "1,5 TB")
}

@Test func meterHistoryIsBounded() {
    for i in 0..<100 { Vitals.record(.gpu, Double(i)) }
    #expect(Vitals.history[.gpu]?.count == Vitals.points && Vitals.history[.gpu]?.last == 1)
    let j = LiveValue(text: "5%", graph: [0.051, 1], bars: true).json
    #expect(j["graph"] as? [Int] == [5, 100] && j["detail"] == nil)
}

@Test func panelSplitsTheScreen() {
    var p = DeckPanel(); p.share = 0.25
    let size = CGSize(width: 200, height: 100)
    for side in PanelSide.allCases {
        p.side = side
        let s = PanelSplit(size: size, panel: p)
        let a = s.panel!.width * s.panel!.height, b = s.grid.width * s.grid.height
        #expect(abs(a - 5000) < 0.01 && abs(a + b - 20000) < 0.01 && !s.panel!.insetBy(dx: 0.1, dy: 0.1).intersects(s.grid))
    }
    p.side = .bottom
    #expect(p.share(x: 0.5, y: 0.7) == 0.3 && p.share(x: 0, y: 0) == 0.8 && p.share(x: 0, y: 1) == 0.12)
    p.on = false
    #expect(PanelSplit(size: size, panel: p).panel == nil)
}

@Test func panelColumnsFollowShape() {
    #expect(DeckPanel.columns(4, aspect: 6) == 4)
    #expect(DeckPanel.columns(4, aspect: 1.6) == 2)
    #expect(DeckPanel.columns(4, aspect: 0.4) == 1)
    #expect(DeckPanel.columns(0, aspect: 2) == 1)
}

@Test func turningKeepsEveryKeyAndComesBack() {
    var lib = DeckLibrary(profiles: [.zoom, .obs])
    let before = lib.profiles
    lib.setOrientation(.port)
    #expect(lib.profiles.allSatisfy { $0.cols == 3 && $0.rows == 5 } && lib.profiles[0].pages == before[0].pages)
    lib.setOrientation(.auto)
    #expect(lib.profiles == before)
}

@Test func gifBecomesVideo() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "vd-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let gif = dir.appending(path: "a.gif")
    let d = CGImageDestinationCreateWithURL(gif as CFURL, "com.compuserve.gif" as CFString, 5, nil)!
    for i in 0..<5 {
        let c = CGContext(data: nil, width: 301, height: 99, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(red: Double(i) / 5, green: 0.3, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 301, height: 99))
        CGImageDestinationAddImage(d, c.makeImage()!, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.2]] as CFDictionary)
    }
    #expect(CGImageDestinationFinalize(d))
    let h = try await MediaImport.convert(gif, into: dir.appending(path: "media"))
    let mp4 = dir.appending(path: "media/\(h).mp4")
    let length = try await AVURLAsset(url: mp4).load(.duration).seconds
    #expect(h.count == 32 && abs(length - 1) < 0.25)
    // O MP4 passa de novo pelo caminho de vídeo.
    let again = try await MediaImport.convert(mp4, into: dir.appending(path: "media"))
    #expect(again.count == 32)
}

@Test func iconTintPicksTheVividColor() {
    let img = NSImage(size: NSSize(width: 100, height: 100), flipped: false) { _ in
        NSColor.white.setFill(); NSRect(x: 0, y: 0, width: 100, height: 100).fill()
        NSColor(deviceRed: 1, green: 0.5, blue: 0, alpha: 1).setFill(); NSRect(x: 20, y: 20, width: 60, height: 60).fill()
        return true
    }
    #expect(DeckStore.tint(img).hasPrefix("#FF"))
    let gray = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { r in NSColor.gray.setFill(); r.fill(); return true }
    #expect(DeckStore.tint(gray) == "#8A8F98")
}

@Test func stripEditsStayInTheStrip() {
    var lib = DeckLibrary(profiles: [.zoom, .obs])
    lib.strips = DeckStrip.ready
    lib.profiles[0].panel = DeckPanel()
    let own = lib.profiles[0].panel!, s = lib.strips![0]
    lib.updatePanel(profile: lib.profiles[0].id, strip: s.id) { $0.share = 0.5; $0.items.removeLast(); $0.background = .aurora }
    #expect(lib.profiles[0].panel!.share == 0.5 && lib.profiles[0].panel!.items == own.items)
    #expect(lib.strips![0].items.count == s.items.count - 1 && lib.strips![0].background == .aurora)
    lib.updatePanel(profile: lib.profiles[0].id, strip: nil) { $0.items = [] }
    #expect(lib.profiles[0].panel!.items.isEmpty && !lib.strips![0].items.isEmpty)
    #expect((try? JSONDecoder().decode(DeckLibrary.self, from: JSONEncoder().encode(lib))) == lib)
}

@Test func readyStripsAreValid() {
    let all = DeckStrip.ready, apps = all.flatMap(\.apps)
    #expect(Set(apps).count == apps.count) // um app nunca disputa duas faixas
    for s in all {
        #expect(Glyphs.all.contains { $0.name == s.glyph } && (1...DeckPanel.maxItems).contains(s.items.count) && s.items.allSatisfy { DeckPanel.accepts($0.action) })
        for k in s.items { if case .glyph(let g) = k.icon { #expect(Glyphs.all.contains { $0.name == g }) } }
    }
}

@Test func nowPlayingParsing() {
    let r = NowPlaying.parse("playing\n61,5\n200000\nhttps://i.scdn.co/image/x\nBanda\nCanção\nde duas linhas", milliseconds: true)
    #expect(r?.playing == true && r?.position == 61.5 && r?.duration == 200 && r?.artist == "Banda" && r?.track == "Canção\nde duas linhas")
    #expect(NowPlaying.parse("", milliseconds: true) == nil)
    #expect(NowPlaying.trusted(URL(string: "https://i.scdn.co/image/x")!))
    #expect(!NowPlaying.trusted(URL(string: "https://scdn.co.evil.com/x")!) && !NowPlaying.trusted(URL(string: "http://i.scdn.co/x")!) && !NowPlaying.trusted(URL(string: "https://evilscdn.co/x")!))
}

@Test func stripFollowsTheAppInUse() {
    let dir = FileManager.default.temporaryDirectory.appending(path: "vd-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let s = DeckStore(folder: dir)
    let own = s.activeID
    s.frontAppChanged("com.tinyspeck.slackmacgap")
    #expect(s.strip?.name == "Slack" && s.activeID == own)
    s.frontAppChanged("com.google.Chrome")
    #expect(s.strip?.name == "Navegador")
    s.frontAppChanged("com.apple.finder")
    #expect(s.strip == nil)
    // Escolha feita à mão volta quando o app não tem faixa própria.
    let focus = s.library.strips!.first { $0.name == "Foco" }!
    s.selectStrip(focus.id)
    s.frontAppChanged("com.spotify.client")
    #expect(s.strip?.name == "Música")
    s.frontAppChanged("com.apple.finder")
    #expect(s.strip?.name == "Foco")
    s.mutate { $0.autoStrips = false }
    s.frontAppChanged("com.spotify.client")
    #expect(s.strip?.name == "Foco")
    s.removeStrip()
    #expect(s.strip == nil && s.library.strips?.contains { $0.name == "Foco" } == false)
}

@Test func hiddenStripsCostNothingButTimersKeepRunning() {
    let dir = FileManager.default.temporaryDirectory.appending(path: "vd-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let s = DeckStore(folder: dir)
    let focus = s.library.strips!.first { $0.name == "Foco" }!, system = s.library.strips!.first { $0.name == "Sistema" }!
    s.selectStrip(focus.id)
    s.toggleTimer(focus.items[0].id, minutes: 25)
    s.selectStrip(nil)
    #expect(s.live[focus.items[0].id.uuidString]?.on == true) // em andamento, fora da tela
    #expect(s.live[focus.items[1].id.uuidString] == nil && s.live[system.items[0].id.uuidString] == nil)
    s.selectStrip(system.id)
    #expect(s.live[system.items[0].id.uuidString] != nil)
}
