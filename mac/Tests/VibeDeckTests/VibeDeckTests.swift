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

/// Same vectors as in android/app/src/test: they make sure both sides speak the same language.
@Test func cryptoVectors() throws {
    let th = DeckCrypto.transcript(commit: Data(repeating: 1, count: 32), mac: Data(repeating: 2, count: 65), phone: Data(repeating: 3, count: 65))
    let k = DeckCrypto.hkdf(Data(0..<32), th, "c2s")
    var ch = SealedChannel(send: k, recv: k)
    _ = try ch.seal(Data("one".utf8))
    let got = [hex(th), DeckCrypto.code(th), hex(k), hex(DeckCrypto.proof(Data(0..<32), "phone", th)), hex(try ch.seal(Data("two".utf8)))]
    #expect(got == ["478394c99590c53539fbb479a93dec8849455fea71c5b6aa407122cf4a42d72f", "818196", "7e32c45db8931f1f563329539088779647bcee1da798d70b9d2500b986efd42f", "e71bc3892595bca9acf1904568d8dcc2d710b9cc6258d7833d6b418ca4b2db56", "755619c02382a32c042f0e44a54cbbfb01c3b1"])
}

/// Simulates the phone with the same primitives.
@Test func handshakeAgreesAndResistsAttacks() throws {
    typealias Key = P256.KeyAgreement.PrivateKey
    let mac = Key(), phone = Key(), eve = Key()
    let pub = phone.publicKey.x963Representation, commit = DeckCrypto.sha256(pub)
    let h = try #require(Handshake(key: mac, commit: commit, phone: pub))
    let ss = try DeckCrypto.agree(phone, mac.publicKey.x963Representation)
    #expect(ss == h.shared)

    // Changing the key after the commitment is refused.
    #expect(Handshake(key: mac, commit: commit, phone: eve.publicKey.x963Representation) == nil)

    // Middleman: each side sees a different digest, so one's proof is useless to the other.
    let secret = h.newSecret
    let evePub = eve.publicKey.x963Representation
    let withEve = try #require(Handshake(key: mac, commit: DeckCrypto.sha256(evePub), phone: evePub))
    let phoneSees = DeckCrypto.transcript(commit: commit, mac: evePub, phone: pub)
    #expect(DeckCrypto.validProof(DeckCrypto.proof(secret, "phone", h.transcript), secret, "phone", h.transcript))
    #expect(!DeckCrypto.validProof(DeckCrypto.proof(secret, "phone", phoneSees), secret, "phone", withEve.transcript))
    #expect(!DeckCrypto.validProof(DeckCrypto.proof(secret, "phone", h.transcript), secret, "mac", h.transcript)) // reflection

    // Whoever steals the secret later cannot open the recorded conversation without the throwaway key.
    var real = h.sessionChannel(secret)
    let recorded = try real.seal(Data("secret".utf8))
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
    let m = try a.seal(Data("hi".utf8))
    #expect(try b.open(m) == Data("hi".utf8))
    #expect(throws: (any Error).self) { try b.open(m) }
}

@Test func everyGlyphFitsItsGrid() {
    for g in Glyphs.all {
        let b = SVGPath.parse(g.path).boundingRect
        #expect(!b.isEmpty && b.minX >= 1 && b.minY >= 1 && b.maxX <= 23 && b.maxY <= 23, "\(g.name): \(b)")
    }
}

@Test func urls() {
    #expect(ActionRunner.normalizedURL("example.com")?.absoluteString == "https://example.com")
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
    if case .folder(let id) = s.page.keys[5]?.action { #expect(s.editing.page(id)?.keys[0]?.action == .back) } else { Issue.record("no folder") }
    s.save()
    #expect(DeckStore(folder: dir).library == s.library)
}

@Test func unreadableDeckIsKept() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "vd-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data("junk".utf8).write(to: dir.appending(path: "deck.json"))
    _ = DeckStore(folder: dir)
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).contains { $0.hasPrefix("deck-unreadable") })
}

@Test func shellReportsFailure() async throws {
    try await ActionRunner.run(.shell("true"))
    await #expect(throws: ActionError.self) { try await ActionRunner.run(.shell("echo bad >&2; exit 3")) }
}

@Test func dragPayloadSurvivesBecomingURL() {
    for a: DeckAction in [.openURL(""), .fader(.volume), .timer(minutes: 25), .multi([])] {
        let s = DragPayload.action(a)
        #expect(DragPayload.read(s) == .action(a))
        #expect(URL(string: s).map(DragPayload.read) == .action(a))
    }
    #expect(DragPayload.read(URL(string: DragPayload.slot(7))!) == .slot(7))
    #expect(DragPayload.read(URL(string: "https://example.com/a")!) == .action(.openURL("https://example.com/a")))
    #expect(DragPayload.read(URL(fileURLWithPath: "/Applications/Safari.app")) == .action(.openApp(path: "/Applications/Safari.app")))
}

@Test func oldDeckFilesStillOpen() throws {
    let json = #"{"profiles":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"A","vibe":"tide","rows":3,"cols":5,"linkedApps":[],"pages":[]}],"restMinutes":5,"haptics":true}"#
    let lib = try JSONDecoder().decode(DeckLibrary.self, from: Data(json.utf8))
    #expect(lib.shape == nil && lib.profiles[0].vibe == "tide")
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
    #expect(OBSClient.auth(password: "password", salt: "salt", challenge: "challenge") == "zTM5ki6L2vVvBQiTG9ckH1Lh64AbnCf6XZ226UmnkIA=")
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
    #expect(o.scenes == ["Screen", "End"] && o.scene == "Screen")
    try await o.run(.record)
    try await until { o.active.contains(.record) }
    try await o.show(name: "", index: 1)
    try await until { o.scene == "End" }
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
    #expect(DiskInfo.size(4.26e9) == "4.3 GB")
    #expect(DiskInfo.size(1.5e12) == "1.5 TB")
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
    // The MP4 goes through the video path again.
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
    #expect(Set(apps).count == apps.count) // an app never competes for two strips
    for s in all {
        #expect(Glyphs.all.contains { $0.name == s.glyph } && (1...DeckPanel.maxItems).contains(s.items.count) && s.items.allSatisfy { DeckPanel.accepts($0.action) })
        for k in s.items { if case .glyph(let g) = k.icon { #expect(Glyphs.all.contains { $0.name == g }) } }
    }
}

@Test func nowPlayingParsing() {
    let r = NowPlaying.parse("playing\n61,5\n200000\nhttps://i.scdn.co/image/x\nBand\nSong\non two lines", milliseconds: true)
    #expect(r?.playing == true && r?.position == 61.5 && r?.duration == 200 && r?.artist == "Band" && r?.track == "Song\non two lines")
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
    #expect(s.strip?.name == "Browser")
    s.frontAppChanged("com.apple.finder")
    #expect(s.strip == nil)
    // A choice made by hand comes back when the app has no strip of its own.
    let focus = s.library.strips!.first { $0.name == "Focus" }!
    s.selectStrip(focus.id)
    s.frontAppChanged("com.spotify.client")
    #expect(s.strip?.name == "Music")
    s.frontAppChanged("com.apple.finder")
    #expect(s.strip?.name == "Focus")
    s.mutate { $0.autoStrips = false }
    s.frontAppChanged("com.spotify.client")
    #expect(s.strip?.name == "Focus")
    s.removeStrip()
    #expect(s.strip == nil && s.library.strips?.contains { $0.name == "Focus" } == false)
}

@Test func hiddenStripsCostNothingButTimersKeepRunning() {
    let dir = FileManager.default.temporaryDirectory.appending(path: "vd-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let s = DeckStore(folder: dir)
    let focus = s.library.strips!.first { $0.name == "Focus" }!, system = s.library.strips!.first { $0.name == "System" }!
    s.selectStrip(focus.id)
    s.toggleTimer(focus.items[0].id, minutes: 25)
    s.selectStrip(nil)
    #expect(s.live[focus.items[0].id.uuidString]?.on == true) // running, off screen
    #expect(s.live[focus.items[1].id.uuidString] == nil && s.live[system.items[0].id.uuidString] == nil)
    s.selectStrip(system.id)
    #expect(s.live[system.items[0].id.uuidString] != nil)
}

@Test func everyTextHasATranslation() throws {
    let src = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Sources/VibeDeck").standardizedFileURL
    let re = #/\bL\("((?:[^"\\]|\\.)*)"/#
    var keys = Set(Vibe.all.map(\.name)), n = 0
    for case let f as URL in FileManager.default.enumerator(at: src, includingPropertiesForKeys: nil)! where f.pathExtension == "swift" {
        for m in try String(contentsOf: f, encoding: .utf8).matches(of: re) {
            keys.insert(String(m.1).replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\\"", with: "\"")); n += 1
        }
    }
    #expect(n > 300)
    func holes(_ s: String) -> [String] { s.matches(of: #/\{\d\}/#).map { String($0.0) }.sorted() }
    let codes = AppLanguage.available(in: i18n)
    #expect(codes.count >= 12)
    for c in codes {
        let table = try #require(AppLanguage.load(c, from: i18n))
        #expect(keys.filter { table[$0]?.isEmpty != false }.sorted() == [], "\(c)")
        // Every language takes the same values.
        #expect(table.filter { holes($0.key) != holes($0.value) }.isEmpty, "\(c)")
    }
}

/// Visible text written straight in the code, without going through L().
@Test func noVisibleTextSkipsTranslation() throws {
    let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Sources/VibeDeck").standardizedFileURL
    let direct = #/(?:Text|Button|Toggle|Label|Picker|TextField|Section|ActionError|help|navigationTitle|name:|hint:|title:)\s*\(?\s*"((?:\p{Lu}| )[^"\n]*\p{Ll}{3,}[^"\n]*)"/#
    let names = Set(["English (US)", "Mission Control", "Zoom", "Slack", "Discord", "Xcode", "CapCut", "VibeDeck", "Glass", "Emoji"])
        .union(Vibe.all.map(\.name))
    var found: [String] = []
    for case let f as URL in FileManager.default.enumerator(at: views, includingPropertiesForKeys: nil)! where f.pathExtension == "swift" && f.lastPathComponent != "LanguageView.swift" {
        for m in try String(contentsOf: f, encoding: .utf8).matches(of: direct) where !names.contains(String(m.1)) && !m.1.contains("\\(") { found.append("\(f.lastPathComponent): \(m.1)") }
    }
    #expect(found == [])
}

private let i18n = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../i18n").standardizedFileURL

@Test func languages() {
    defer { AppLanguage.preview("en", from: nil) }
    #expect(DeckLibrary.starter.profiles[0].name == "Everyday" && L("{0} columns", 7) == "7 columns" && DiskInfo.size(1.5e9) == "1.5 GB")
    #expect(AppLanguage.resolve(.english).code == "en" && !AppLanguage.rightToLeft)
    AppLanguage.preview("pt", from: i18n)
    #expect(DeckLibrary.starter.profiles[0].name == "Dia a dia" && L("{0} columns", 7) == "7 colunas" && DiskInfo.size(1.5e9) == "1,5 GB")
    #expect(L("not in the table {0}", 1) == "not in the table 1")
    AppLanguage.preview("ar", from: i18n)
    #expect(AppLanguage.rightToLeft && 1.5.formatted(.number.locale(AppLanguage.locale)).contains("1"))
}

@Test func systemLanguageFindsItsTranslation() {
    let have = AppLanguage.available(in: i18n)
    let want = ["en-US": "en", "pt-BR": "pt", "pt-PT": "pt", "es-419": "es", "fr-CA": "fr", "de-AT": "de", "it": "it", "ja-JP": "ja", "ko-KR": "ko", "ru-RU": "ru",
                "hi-IN": "hi", "ar-EG": "ar", "zh-Hans-CN": "zh-Hans", "zh-CN": "zh-Hans", "zh-Hant-TW": "zh-Hant", "zh-HK": "zh-Hant", "sw-KE": "en"]
    for (tag, code) in want { #expect(AppLanguage.match(tag, have) == code, "\(tag)") }
}
