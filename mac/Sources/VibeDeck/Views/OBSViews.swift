import SwiftUI

struct OBSScenePicker: View {
    @ObservedObject private var obs = OBSClient.shared
    let name: String, index: Int
    let pick: (String, Int) -> Void

    var body: some View {
        Picker("Cena", selection: Binding(get: { name.isEmpty ? "#\(index)" : name }, set: { v in v.hasPrefix("#") ? pick("", Int(v.dropFirst()) ?? 0) : pick(v, 0) })) {
            Section("Pela posição na lista") { ForEach(0..<10, id: \.self) { Text("Cena \($0 + 1)").tag("#\($0)") } }
            Section("Pelo nome") {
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
            if obs.status == .ready { Text("Conectado ao OBS.").foregroundStyle(.secondary) } else {
                Text("Conectar ao OBS").fontWeight(.medium)
                Text("No OBS, abra Ferramentas → Configurações do servidor WebSocket, marque Ativar servidor e copie a senha para cá.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    SecureField(obs.hasPassword ? "Senha guardada" : "Senha do servidor", text: $password).textFieldStyle(.roundedBorder).onSubmit(save)
                    Button("Conectar", action: save)
                }
                if obs.status == .needsPassword { Text(obs.hasPassword ? "O OBS não aceitou essa senha." : "O OBS está pedindo a senha.").foregroundStyle(.orange) }
                Text("A senha fica no Keychain deste Mac.").font(.caption).foregroundStyle(.secondary)
            }
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.5)))
    }

    private func save() {
        if password.isEmpty { obs.disconnect(); obs.connect() } else { obs.setPassword(password) }
        password = ""
    }
}
