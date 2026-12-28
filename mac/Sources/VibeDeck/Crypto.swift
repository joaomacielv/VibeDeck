import CryptoKit
import Foundation
import Security

/// Protocol v2. Every connection starts with P-256 ECDH over throwaway keys, so recorded traffic
/// cannot be opened later, even with the pairing secret in hand.
///   phone → commit = SHA256(phone key)
///   Mac   → Mac key
///   phone → phone key                  (from here on, everything is encrypted)
///   phone → hello + proof of the secret   Mac → session + proof of the secret, or pair
/// The proofs cover the handshake digest: a middleman would have a different digest and be refused.
/// The prior commitment prevents picking keys until the 6-digit code matches.
enum DeckCrypto {
    static func sha256(_ parts: Data...) -> Data {
        var h = SHA256()
        parts.forEach { h.update(data: $0) }
        return Data(h.finalize())
    }

    static func transcript(commit: Data, mac: Data, phone: Data) -> Data {
        sha256(Data("vibedeck-v2".utf8), commit, mac, phone)
    }

    static func code(_ transcript: Data) -> String {
        let n = sha256(Data("sas".utf8), transcript).prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) } % 1_000_000
        return String(format: "%06d", n)
    }

    static func agree(_ key: P256.KeyAgreement.PrivateKey, _ peer: Data) throws -> Data {
        try key.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(x963Representation: peer)).withUnsafeBytes { Data($0) }
    }

    static func hkdf(_ ikm: Data, _ salt: Data, _ info: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: ikm), salt: salt, info: Data(info.utf8), outputByteCount: 32)
    }

    static func proof(_ secret: Data, _ role: String, _ transcript: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data(role.utf8) + transcript, using: SymmetricKey(data: secret)))
    }

    static func validProof(_ p: Data, _ secret: Data, _ role: String, _ transcript: Data) -> Bool {
        HMAC<SHA256>.isValidAuthenticationCode(p, authenticating: Data(role.utf8) + transcript, using: SymmetricKey(data: secret))
    }
}

/// The Mac's side of the handshake, without networking, so it can be tested.
struct Handshake {
    let shared: Data
    let transcript: Data
    init?(key: P256.KeyAgreement.PrivateKey, commit: Data, phone: Data) {
        guard DeckCrypto.sha256(phone) == commit, let s = try? DeckCrypto.agree(key, phone) else { return nil }
        shared = s
        transcript = DeckCrypto.transcript(commit: commit, mac: key.publicKey.x963Representation, phone: phone)
    }
    var code: String { DeckCrypto.code(transcript) }
    var newSecret: Data { DeckCrypto.hkdf(shared, transcript, "pair").withUnsafeBytes { Data($0) } }
    func openingChannel() -> SealedChannel {
        SealedChannel(send: DeckCrypto.hkdf(shared, transcript, "pre-s2c"), recv: DeckCrypto.hkdf(shared, transcript, "pre-c2s"))
    }
    func sessionChannel(_ secret: Data) -> SealedChannel {
        SealedChannel(send: DeckCrypto.hkdf(shared + secret, transcript, "s2c"), recv: DeckCrypto.hkdf(shared + secret, transcript, "c2s"))
    }
}

/// Pairing secrets in the Keychain, readable only by this app.
enum SecretStore {
    private static func query(_ id: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "app.vibedeck.mac.pairing", kSecAttrAccount: id]
    }
    static func read(_ id: String) -> Data? {
        var q = query(id), out: CFTypeRef?
        q[kSecReturnData] = true
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }
    static func write(_ id: String, _ d: Data) -> Bool {
        delete(id)
        var q = query(id)
        q[kSecValueData] = d
        q[kSecAttrLabel] = L("VibeDeck: paired phone")
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
    static func delete(_ id: String) { SecItemDelete(query(id) as CFDictionary) }
}

struct SealedChannel {
    private let sendKey: SymmetricKey, recvKey: SymmetricKey
    private var sent: UInt64 = 0, received: UInt64 = 0

    init(send: SymmetricKey, recv: SymmetricKey) { sendKey = send; recvKey = recv }

    private static func nonce(_ n: UInt64) throws -> AES.GCM.Nonce {
        try AES.GCM.Nonce(data: Data(count: 4) + withUnsafeBytes(of: n.bigEndian) { Data($0) })
    }
    mutating func seal(_ d: Data) throws -> Data {
        let box = try AES.GCM.seal(d, using: sendKey, nonce: Self.nonce(sent))
        sent += 1
        return box.ciphertext + box.tag
    }
    mutating func open(_ d: Data) throws -> Data {
        guard d.count >= 16 else { throw CryptoKitError.incorrectParameterSize }
        let box = try AES.GCM.SealedBox(nonce: Self.nonce(received), ciphertext: d.dropLast(16), tag: d.suffix(16))
        let out = try AES.GCM.open(box, using: recvKey)
        received += 1
        return out
    }
}
