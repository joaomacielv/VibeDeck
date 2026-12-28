import SwiftUI

struct OBSScenePicker: View {
    @ObservedObject private var obs = OBSClient.shared
    let name: String, index: Int
    let pick: (String, Int) -> Void

    var body: some View {
        Picker(L("Scene"), selection: Binding(get: { name.isEmpty ? "#\(index)" : name }, set: { v in v.hasPrefix("#") ? pick("", Int(v.dropFirst()) ?? 0) : pick(v, 0) })) {
            Section(L("By Position in the List")) { ForEach(0..<10, id: \.self) { Text(L("Scene {0}", $0 + 1)).tag("#\($0)") } }
            Section(L("By Name")) {
                if !name.isEmpty, !obs.scenes.contains(name) { Text(name).tag(name) }
                ForEach(obs.scenes, id: \.self) { Text($0).tag($0) }
            }
        }.labelsHidden()
    }
}

struct OBSStatus: View {
    @ObservedObject private var obs = OBSClient.shared
    @State private var password = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if obs.status == .ready { Text(L("Connected to OBS.")).foregroundStyle(.secondary) } else {
                Text(L("Connect to OBS")).fontWeight(.medium)
                Text(L("In OBS, open Tools → WebSocket Server Settings, check Enable WebSocket server, and copy the password here.")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    SecureField(obs.hasPassword ? L("Password saved") : L("Server password"), text: $password).textFieldStyle(.roundedBorder).onSubmit(save)
                    Button(L("Connect"), action: save)
                }
                if obs.status == .needsPassword { Text(obs.hasPassword ? L("OBS didn’t accept that password.") : L("OBS is asking for the password.")).foregroundStyle(.orange) }
                Text(L("The password is kept in this Mac’s Keychain.")).font(.caption).foregroundStyle(.secondary)
            }
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.5)))
    }

    private func save() {
        if password.isEmpty { obs.disconnect(); obs.connect() } else { obs.setPassword(password) }
        password = ""
    }
}
