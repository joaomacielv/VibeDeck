import AppKit
import CryptoKit
import Foundation

enum OBSCommand: String, Codable, CaseIterable {
    case record, pauseRecord, stream, virtualCamera, saveReplay, micMute

    var request: String {
        switch self {
        case .record: "ToggleRecord"
        case .pauseRecord: "ToggleRecordPause"
        case .stream: "ToggleStream"
        case .virtualCamera: "ToggleVirtualCam"
        case .saveReplay: "SaveReplayBuffer"
        case .micMute: "ToggleInputMute"
        }
    }
    var title: String {
        switch self {
        case .record: L("Record")
        case .pauseRecord: L("Pause recording")
        case .stream: L("Stream")
        case .virtualCamera: L("Virtual camera")
        case .saveReplay: L("Save replay")
        case .micMute: L("OBS mic")
        }
    }
    var glyph: String {
        switch self {
        case .record: "record"
        case .pauseRecord: "pause"
        case .stream: "broadcast"
        case .virtualCamera: "camera"
        case .saveReplay: "undo"
        case .micMute: "mic"
        }
    }
}

/// Talks to OBS through its built-in WebSocket server (protocol v5), only on this Mac.
final class OBSClient: ObservableObject {
    static let shared = OBSClient()
    enum Status: Equatable { case off, connecting, needsPassword, ready }

    @Published private(set) var status = Status.off
    @Published private(set) var scenes: [String] = []
    private(set) var scene = ""
    private(set) var active: Set<OBSCommand> = []
    var onChange: () -> Void = {}

    private static let account = "obs-websocket"
    private var url = URL(string: "ws://127.0.0.1:4455")!
    private var task: URLSessionWebSocketTask?
    private var waiting: [String: CheckedContinuation<[String: Any], Error>] = [:]
    private var mic: String?
    private var lastTry = Date.distantPast

    var hasPassword: Bool { SecretStore.read(Self.account) != nil }
    func setPassword(_ s: String) {
        if s.isEmpty { SecretStore.delete(Self.account) } else { _ = SecretStore.write(Self.account, Data(s.utf8)) }
        disconnect()
        connect()
    }

    /// Called every second while there are OBS keys in the deck.
    func keepAlive() {
        guard status == .off, Date.now.timeIntervalSince(lastTry) > 4,
              !NSRunningApplication.runningApplications(withBundleIdentifier: "com.obsproject.obs-studio").isEmpty else { return }
        connect()
    }

    func connect(_ override: URL? = nil) {
        if let override { url = override }
        lastTry = .now
        status = .connecting
        let t = URLSession.shared.webSocketTask(with: url)
        task = t
        t.resume()
        listen(t)
    }

    func disconnect(_ s: Status = .off) {
        task?.cancel()
        task = nil
        waiting.values.forEach { $0.resume(throwing: ActionError(L("OBS disconnected"))) }
        waiting = [:]
        active = []
        scene = ""
        mic = nil
        status = s
        onChange()
    }

    private func listen(_ t: URLSessionWebSocketTask) {
        Task {
            do {
                while task === t {
                    let m = try await t.receive()
                    guard task === t else { return }
                    let d: Data = switch m { case .string(let s): Data(s.utf8); case .data(let d): d; @unknown default: Data() }
                    if let o = try JSONSerialization.jsonObject(with: d) as? [String: Any], let op = o["op"] as? Int { handle(op, o["d"] as? [String: Any] ?? [:]) }
                }
            } catch {
                guard task === t else { return }
                // 4009: wrong password.
                disconnect(t.closeCode.rawValue == 4009 ? .needsPassword : .off)
            }
        }
    }

    static func auth(password: String, salt: String, challenge: String) -> String {
        let secret = DeckCrypto.sha256(Data((password + salt).utf8)).base64EncodedString()
        return DeckCrypto.sha256(Data((secret + challenge).utf8)).base64EncodedString()
    }

    private func write(_ op: Int, _ d: [String: Any]) {
        guard let j = try? JSONSerialization.data(withJSONObject: ["op": op, "d": d]) else { return }
        task?.send(.string(String(decoding: j, as: UTF8.self))) { _ in }
    }

    private func handle(_ op: Int, _ d: [String: Any]) {
        switch op {
        case 0:
            var id: [String: Any] = ["rpcVersion": 1, "eventSubscriptions": 1 << 2 | 1 << 3 | 1 << 6] // scenes, inputs, outputs
            if let a = d["authentication"] as? [String: String] {
                guard let p = SecretStore.read(Self.account) else { return disconnect(.needsPassword) }
                id["authentication"] = Self.auth(password: String(decoding: p, as: UTF8.self), salt: a["salt"] ?? "", challenge: a["challenge"] ?? "")
            }
            write(1, id)
        case 2:
            status = .ready
            Task { await sync() }
        case 5: event(d["eventType"] as? String ?? "", d["eventData"] as? [String: Any] ?? [:])
        case 7:
            guard let c = waiting.removeValue(forKey: d["requestId"] as? String ?? "") else { return }
            let s = d["requestStatus"] as? [String: Any]
            if s?["result"] as? Bool == true { c.resume(returning: d["responseData"] as? [String: Any] ?? [:]) }
            else { c.resume(throwing: ActionError(s?["code"] as? Int == 604 ? L("Turn on the replay buffer in OBS") : L("OBS refused: {0}", s?["comment"] as? String ?? L("action not available right now")))) }
        default: break
        }
    }

    private func event(_ type: String, _ d: [String: Any]) {
        func set(_ c: OBSCommand, _ on: Bool?) { if on == true { active.insert(c) } else { active.remove(c) } }
        switch type {
        case "CurrentProgramSceneChanged": scene = d["sceneName"] as? String ?? scene
        case "SceneListChanged": scenes = Self.names(d)
        case "RecordStateChanged":
            set(.record, d["outputActive"] as? Bool)
            if let s = d["outputState"] as? String { set(.pauseRecord, s.hasSuffix("_PAUSED")) }
        case "StreamStateChanged": set(.stream, d["outputActive"] as? Bool)
        case "VirtualcamStateChanged": set(.virtualCamera, d["outputActive"] as? Bool)
        case "InputMuteStateChanged": if d["inputName"] as? String == mic { set(.micMute, d["inputMuted"] as? Bool) }
        default: return
        }
        onChange()
    }

    /// OBS lists from bottom to top; here it is in the order shown in its window.
    private static func names(_ d: [String: Any]) -> [String] {
        (d["scenes"] as? [[String: Any]] ?? []).compactMap { $0["sceneName"] as? String }.reversed()
    }

    private func sync() async {
        if let l = try? await request("GetSceneList") { scenes = Self.names(l); scene = l["currentProgramSceneName"] as? String ?? "" }
        if let i = try? await request("GetSpecialInputs") { mic = i["mic1"] as? String }
        for (r, c) in [("GetRecordStatus", OBSCommand.record), ("GetStreamStatus", .stream), ("GetVirtualCamStatus", .virtualCamera)] {
            if let s = try? await request(r) {
                if s["outputActive"] as? Bool == true { active.insert(c) }
                if s["outputPaused"] as? Bool == true { active.insert(.pauseRecord) }
            }
        }
        if let mic, let m = try? await request("GetInputMute", ["inputName": mic]), m["inputMuted"] as? Bool == true { active.insert(.micMute) }
        onChange()
    }

    private func request(_ type: String, _ data: [String: Any] = [:]) async throws -> [String: Any] {
        switch status {
        case .ready: break
        case .needsPassword: throw ActionError(L("Enter the OBS password in the Mac app"))
        default: throw ActionError(L("Open OBS and turn on its WebSocket server"))
        }
        let id = UUID().uuidString
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.waiting.removeValue(forKey: id)?.resume(throwing: ActionError(L("OBS didn’t respond"))) }
        return try await withCheckedThrowingContinuation { c in
            waiting[id] = c
            write(6, ["requestType": type, "requestId": id, "requestData": data])
        }
    }

    func run(_ c: OBSCommand) async throws {
        if c == .micMute {
            guard status != .ready || mic != nil else { throw ActionError(L("OBS has no microphone set up")) }
            _ = try await request(c.request, ["inputName": mic ?? ""])
        } else { _ = try await request(c.request) }
    }

    /// Without a set name, uses the position in the scene list.
    func sceneName(_ name: String, _ index: Int) -> String? { !name.isEmpty ? name : scenes.indices.contains(index) ? scenes[index] : nil }

    func show(name: String, index: Int) async throws {
        if status == .ready, sceneName(name, index) == nil { throw ActionError(L("OBS has no scene {0}", index + 1)) }
        _ = try await request("SetCurrentProgramScene", ["sceneName": sceneName(name, index) ?? ""])
    }
}
