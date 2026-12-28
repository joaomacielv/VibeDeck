import CryptoKit
import Foundation
import Network

struct PairedDevice: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var lastSeen: Date
}

struct PairRequest: Identifiable {
    let id = UUID()
    let deviceName: String
    let code: String
    let client: DeckClient
}

/// A phone connection.
final class DeckClient: Identifiable {
    let id = UUID()
    let conn: NWConnection
    var deviceID = ""
    var deviceName = ""
    var channel: SealedChannel?
    var ready = false
    var pageID: UUID?
    var version = 0
    var ratio: Double?
    var portrait = false
    var lastState: [String: LiveValue] = [:]

    fileprivate let key = P256.KeyAgreement.PrivateKey() // valid only for this connection
    fileprivate var commit: Data?
    fileprivate var hand: Handshake?
    fileprivate var session = false        // already using the final keys
    fileprivate var newSecret: Data?       // pairing not finished yet
    fileprivate var deciding = false       // waiting for a person to check the code

    init(_ c: NWConnection) { conn = c }

    fileprivate func sendPlain(_ o: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: o) else { return }
        let ctx = NWConnection.ContentContext(identifier: "t", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        conn.send(content: d, contentContext: ctx, completion: .idempotent)
    }

    func send(_ o: [String: Any]) { if ready { sendSealed(o) } }

    fileprivate func sendSealed(_ o: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: o), let sealed = try? channel?.seal(d) else { return }
        let ctx = NWConnection.ContentContext(identifier: "b", metadata: [NWProtocolWebSocket.Metadata(opcode: .binary)])
        conn.send(content: sealed, contentContext: ctx, completion: .idempotent)
    }
}

final class DeckServer: ObservableObject {
    static let port: UInt16 = 48620

    @Published private(set) var clients: [DeckClient] = []
    @Published private(set) var devices: [PairedDevice] = []
    @Published var pairing: PairRequest?
    @Published private(set) var failure: String?
    /// New phones are only accepted while the Connect window is open.
    var acceptsPairing = false
    private static let expiry: TimeInterval = 30 * 86_400

    var onReady: (DeckClient) -> Void = { _ in }
    var onMessage: (DeckClient, [String: Any]) -> Void = { _, _ in }

    private var listener: NWListener?
    private var sockets: [UUID: DeckClient] = [:]
    private var quietUntil = Date.distantPast
    private let file: URL
    private let macID: String
    let macName = Host.current().localizedName ?? "Mac"

    init(folder: URL) {
        file = folder.appending(path: "devices.json")
        let idFile = folder.appending(path: "mac-id")
        if let s = try? String(contentsOf: idFile, encoding: .utf8) { macID = s } else {
            macID = UUID().uuidString
            try? macID.write(to: idFile, atomically: true, encoding: .utf8)
        }
        if let d = try? Data(contentsOf: file), let l = try? JSONDecoder().decode([PairedDevice].self, from: d) { devices = l }
        expireOld()
    }

    func start() {
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        tcp.keepaliveInterval = 5
        tcp.keepaliveCount = 3
        tcp.noDelay = true
        let params = NWParameters(tls: nil, tcp: tcp)
        params.allowLocalEndpointReuse = true
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        ws.maximumMessageSize = 64 * 1024
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        do {
            let l = try NWListener(using: params, on: NWEndpoint.Port(rawValue: Self.port)!)
            l.service = NWListener.Service(name: macName, type: "_vibedeck._tcp")
            l.newConnectionHandler = { c in MainActor.assumeIsolated { self.accept(c) } }
            l.stateUpdateHandler = { s in MainActor.assumeIsolated { self.listenerChanged(s) } }
            l.start(queue: .main)
            listener = l
        } catch { retry(error) }
    }

    private func listenerChanged(_ s: NWListener.State) {
        switch s {
        case .ready: failure = nil
        case .failed(let e): retry(e)
        default: break
        }
    }

    private func retry(_ e: Error) {
        failure = L("Port {0} is busy or blocked. Trying again…", Self.port)
        listener?.cancel()
        listener = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.start() }
    }

    private func accept(_ c: NWConnection) {
        guard LocalNetwork.allows(c.endpoint), sockets.count < 16,
              sockets.values.filter({ LocalNetwork.host($0.conn.endpoint) == LocalNetwork.host(c.endpoint) }).count < 5 else { c.cancel(); return }
        let client = DeckClient(c)
        sockets[client.id] = client
        c.stateUpdateHandler = { s in
            MainActor.assumeIsolated {
                switch s {
                case .failed, .cancelled: self.drop(client)
                default: break
                }
            }
        }
        c.start(queue: .main)
        receive(client)
        // Whoever does not identify quickly is disconnected; checking the code allows more time.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { if !client.ready, !client.deciding { client.conn.cancel() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 180) { if !client.ready { client.conn.cancel() } }
    }

    private func drop(_ c: DeckClient) {
        guard sockets.removeValue(forKey: c.id) != nil else { return }
        clients.removeAll { $0 === c }
        if pairing?.client === c { pairing = nil }
        c.conn.cancel()
    }

    private func receive(_ c: DeckClient) {
        c.conn.receiveMessage { data, context, _, error in
            MainActor.assumeIsolated {
                // Pings arrive here as an empty message (the reply is automatic); they are not a disconnection.
                let ws = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
                if error == nil, let op = ws?.opcode, op == .ping || op == .pong { self.receive(c); return }
                guard error == nil, let data, !data.isEmpty else { self.drop(c); return }
                if self.handle(c, data) { self.receive(c) } else { self.drop(c) }
            }
        }
    }

    /// Returns false to close the connection.
    private func handle(_ c: DeckClient, _ raw: Data) -> Bool {
        if c.channel != nil {
            guard let d = try? c.channel?.open(raw), let m = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return false }
            guard c.session else { return identify(c, m) }
            if !c.ready {
                // First message with the final keys: the phone has finished on its side.
                if let secret = c.newSecret {
                    guard SecretStore.write(c.deviceID, secret) else { failure = L("Keychain refused to save the pairing."); return false }
                    c.newSecret = nil
                    devices.removeAll { $0.id == c.deviceID }
                    devices.append(PairedDevice(id: c.deviceID, name: c.deviceName, lastSeen: .now))
                }
                c.ready = true
                for old in clients where old.deviceID == c.deviceID { drop(old) }
                clients.append(c)
                if let i = devices.firstIndex(where: { $0.id == c.deviceID }) {
                    devices[i].lastSeen = .now
                    devices[i].name = c.deviceName
                }
                saveDevices()
                onReady(c)
            }
            onMessage(c, m)
            return true
        }
        guard raw.count < 1024, let m = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else { return false }
        func bytes(_ k: String) -> Data? { (m[k] as? String).flatMap { Data(base64Encoded: $0) } }
        switch m["t"] as? String {
        case "commit":
            guard c.commit == nil, let h = bytes("h"), h.count == 32 else { return false }
            c.commit = h
            c.sendPlain(["t": "key", "k": c.key.publicKey.x963Representation.base64EncodedString()])
            return true
        case "key":
            guard let h = c.commit, let pub = bytes("k"), let hand = Handshake(key: c.key, commit: h, phone: pub) else { return false }
            c.hand = hand
            c.channel = hand.openingChannel()
            return true
        case "hello": c.sendPlain(["t": "denied"]); return true // old app version
        default: return false
        }
    }

    private func identify(_ c: DeckClient, _ m: [String: Any]) -> Bool {
        guard c.deviceID.isEmpty, let hand = c.hand, m["t"] as? String == "hello",
              let id = m["id"] as? String, UUID(uuidString: id) != nil else { return false }
        c.deviceID = id
        c.deviceName = String((m["name"] as? String ?? "Android").filter { !$0.isNewline }.prefix(40))
        c.version = m["ver"] as? Int ?? 0
        if let w = m["w"] as? Double, let h = m["h"] as? Double, w > 0, h > 0 { c.ratio = min(3, max(1, max(w, h) / min(w, h))) }
        expireOld()
        if devices.contains(where: { $0.id == id }), let secret = SecretStore.read(id),
           let p = (m["proof"] as? String).flatMap({ Data(base64Encoded: $0) }), DeckCrypto.validProof(p, secret, "phone", hand.transcript) {
            openSession(c, secret: secret)
        } else if !acceptsPairing {
            c.sendSealed(["t": "closed"])
        } else if pairing != nil || Date.now < quietUntil {
            c.sendSealed(["t": "busy"])
        } else {
            c.deciding = true
            c.sendSealed(["t": "pair", "mac": macID, "name": macName])
            pairing = PairRequest(deviceName: c.deviceName, code: hand.code, client: c)
        }
        return true
    }

    private func openSession(_ c: DeckClient, secret: Data) {
        guard let hand = c.hand else { return }
        c.sendSealed(["t": "session", "mac": macID, "name": macName, "proof": DeckCrypto.proof(secret, "mac", hand.transcript).base64EncodedString()])
        c.channel = hand.sessionChannel(secret)
        c.session = true
    }

    func answerPairing(_ r: PairRequest, accept: Bool) {
        pairing = nil
        guard accept, let secret = r.client.hand?.newSecret else {
            quietUntil = .now + 10
            r.client.sendSealed(["t": "denied"])
            return
        }
        r.client.newSecret = secret
        openSession(r.client, secret: secret)
    }

    private func expireOld() {
        let old = devices.filter { d in (Date.now.timeIntervalSince(d.lastSeen) > Self.expiry || SecretStore.read(d.id) == nil) && !clients.contains { $0.deviceID == d.id } }
        guard !old.isEmpty else { return }
        old.forEach { SecretStore.delete($0.id) }
        devices.removeAll { d in old.contains(d) }
        saveDevices()
    }

    func forget(_ d: PairedDevice) {
        SecretStore.delete(d.id)
        devices.removeAll { $0.id == d.id }
        saveDevices()
        for c in clients where c.deviceID == d.id { drop(c) }
    }

    private func saveDevices() {
        guard let d = try? JSONEncoder().encode(devices) else { return }
        try? d.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// IPv4 addresses on the local network, for manual connection.
    static var localAddresses: [String] {
        var out: [String] = []
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var p = head
        while let i = p {
            defer { p = i.pointee.ifa_next }
            guard let a = i.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET),
                  i.pointee.ifa_flags & UInt32(IFF_LOOPBACK) == 0, String(cString: i.pointee.ifa_name).hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(a, socklen_t(a.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                out.append(String(cString: host))
            }
        }
        return out.filter { !$0.hasPrefix("169.254") }
    }
}

/// Only accepts connections coming from the local network itself.
enum LocalNetwork {
    static func host(_ e: NWEndpoint) -> String { if case .hostPort(let h, _) = e { "\(h)" } else { "" } }

    static func allows(_ e: NWEndpoint) -> Bool {
        guard case .hostPort(let h, _) = e else { return false }
        switch h {
        case .ipv4(let a): return allows([UInt8](a.rawValue))
        case .ipv6(let a):
            if let v4 = a.asIPv4 { return allows([UInt8](v4.rawValue)) }
            let b = [UInt8](a.rawValue)
            return a.isLoopback || (b[0] == 0xFE && b[1] & 0xC0 == 0x80) || b[0] & 0xFE == 0xFC
        default: return false
        }
    }
    private static func allows(_ b: [UInt8]) -> Bool {
        b[0] == 127 || b[0] == 10 || (b[0] == 172 && b[1] & 0xF0 == 16) || (b[0] == 192 && b[1] == 168) || (b[0] == 169 && b[1] == 254)
    }
}

/// Serves the APK on the local network only after a click, at an address drawn at random each time.
final class APKServer {
    static let port: UInt16 = 48621
    private var listener: NWListener?
    let path = "/" + DeckCrypto.sha256(Data(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })).prefix(8).map { String(format: "%02x", $0) }.joined() + "/VibeDeck.apk"
    static var apk: URL? { Bundle.main.url(forResource: "VibeDeck", withExtension: "apk") }

    func start() {
        guard listener == nil, Self.apk != nil else { return }
        let p = NWParameters.tcp
        p.allowLocalEndpointReuse = true
        listener = try? NWListener(using: p, on: NWEndpoint.Port(rawValue: Self.port)!)
        listener?.newConnectionHandler = { [path] c in
            guard MainActor.assumeIsolated({ LocalNetwork.allows(c.endpoint) }) else { c.cancel(); return }
            c.start(queue: .main)
            c.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                MainActor.assumeIsolated { Self.respond(c, path, String(decoding: data ?? Data(), as: UTF8.self)) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 120) { c.cancel() }
        }
        listener?.start(queue: .main)
    }

    func stop() { listener?.cancel(); listener = nil }

    private static func respond(_ c: NWConnection, _ path: String, _ request: String) {
        let ok = request.hasPrefix("GET \(path) ") || request.hasPrefix("HEAD \(path) ")
        let body = ok ? (apk.flatMap { try? Data(contentsOf: $0) } ?? Data()) : Data()
        let head = "HTTP/1.1 \(ok ? "200 OK" : "404 Not Found")\r\nContent-Type: application/vnd.android.package-archive\r\n"
            + "Content-Disposition: attachment; filename=\"VibeDeck.apk\"\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        let payload = Data(head.utf8) + (request.hasPrefix("HEAD ") ? Data() : body)
        c.send(content: payload, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in c.cancel() })
    }
}
