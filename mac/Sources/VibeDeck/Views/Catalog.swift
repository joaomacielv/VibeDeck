import SwiftUI

struct CatalogItem: Identifiable {
    let name: String
    let hint: String
    let action: DeckAction
    var id: String { name }
}

enum Catalog {
    static let groups: [(name: String, items: [CatalogItem])] = [
        ("Essenciais", [
            .init(name: "Abrir app", hint: "Abre ou traz para a frente", action: .openApp(path: "")),
            .init(name: "Atalho de teclado", hint: "Aperta uma combinação, como ⌘C", action: .hotkey(code: 0, mods: 0, label: "")),
            .init(name: "Abrir site", hint: "No navegador padrão", action: .openURL("")),
            .init(name: "Arquivo ou pasta", hint: "Abre no Finder ou no app certo", action: .openPath("")),
            .init(name: "Digitar texto", hint: "Escreve por você em qualquer app", action: .typeText("")),
        ]),
        ("Som e mídia", [
            .init(name: "Tocando agora", hint: "Música, artista e capa", action: .nowPlaying),
            .init(name: "Play e pausa", hint: "Controla o que estiver tocando", action: .media(.playPause)),
            .init(name: "Próxima faixa", hint: "Pula a música", action: .media(.next)),
            .init(name: "Faixa anterior", hint: "Volta a música", action: .media(.previous)),
            .init(name: "Fader de volume", hint: "Arraste o dedo na tecla", action: .fader(.volume)),
            .init(name: "Mudo do microfone", hint: "Mostra se você está no mudo", action: .system(.micMute)),
            .init(name: "Fader do microfone", hint: "Ajusta o ganho de entrada", action: .fader(.mic)),
            .init(name: "Tocar um som", hint: "Toque de novo para parar", action: .sound(path: "")),
            .init(name: "Mudo do som", hint: "Silencia o Mac", action: .media(.mute)),
            .init(name: "Aumentar volume", hint: "Um passo por toque", action: .media(.volumeUp)),
            .init(name: "Diminuir volume", hint: "Um passo por toque", action: .media(.volumeDown)),
        ]),
        ("Seu Mac", [
            .init(name: "Captura de tela", hint: "Abre o painel de captura", action: .system(.screenshot)),
            .init(name: "Ver todas as janelas", hint: "Mission Control", action: .system(.missionControl)),
            .init(name: "Mostrar a mesa", hint: "Afasta todas as janelas", action: .system(.showDesktop)),
            .init(name: "Modo claro ou escuro", hint: "Alterna a aparência", action: .system(.darkMode)),
            .init(name: "Bloquear o Mac", hint: "Vai para a tela de senha", action: .system(.lockScreen)),
            .init(name: "Apagar a tela", hint: "Sem suspender o Mac", action: .system(.sleepDisplay)),
            .init(name: "Painel de emojis", hint: "Para inserir onde você digita", action: .system(.emojiPanel)),
            .init(name: "Aumentar brilho", hint: "Da tela do Mac", action: .media(.brightnessUp)),
            .init(name: "Diminuir brilho", hint: "Da tela do Mac", action: .media(.brightnessDown)),
        ]),
        ("Ao vivo", [
            .init(name: "Timer", hint: "Toque inicia, segurar zera", action: .timer(minutes: 25)),
            .init(name: "Contador", hint: "Toque soma, segurar zera", action: .counter),
            .init(name: "Relógio", hint: "Hora do Mac", action: .clock),
            .init(name: "Uso da CPU", hint: "Atualiza a cada segundo", action: .monitor(.cpu)),
            .init(name: "Uso da memória", hint: "Atualiza a cada segundo", action: .monitor(.memory)),
            .init(name: "Uso da GPU", hint: "Placa de vídeo e memória dela", action: .monitor(.gpu)),
            .init(name: "Temperatura", hint: "Média dos sensores do chip", action: .monitor(.temperature)),
            .init(name: "Espaço em disco", hint: "% usada e GB livres", action: .disk(path: "/")),
            .init(name: "Bateria do Mac", hint: "Carga atual", action: .monitor(.battery)),
        ]),
        ("OBS", OBSCommand.allCases.map { CatalogItem(name: $0.title, hint: "Direto no OBS aberto", action: .obs($0)) }
            + [CatalogItem(name: "Trocar de cena", hint: "Acende na cena que está no ar", action: .obsScene(name: "", index: 0))]),
        ("Automação", [
            .init(name: "Sequência", hint: "Várias ações em um toque", action: .multi([])),
            .init(name: "Alternar", hint: "Um toque liga, outro desliga", action: .toggle(.none, .none)),
            .init(name: "Requisição web", hint: "Casa inteligente e automações", action: .request(method: "GET", url: "")),
            .init(name: "Atalho do Mac", hint: "Roda um atalho do app Atalhos", action: .shortcut("")),
            .init(name: "Comando do Terminal", hint: "Executa no zsh", action: .shell("")),
        ]),
        ("Navegação", [
            .init(name: "Pasta de teclas", hint: "Abre outra grade", action: .folder(UUID())),
            .init(name: "Trocar de perfil", hint: "Muda o deck inteiro", action: .profile(UUID())),
            .init(name: "Próxima página", hint: "Também dá para deslizar", action: .nextPage),
            .init(name: "Página anterior", hint: "Também dá para deslizar", action: .previousPage),
            .init(name: "Voltar", hint: "Sai da pasta", action: .back),
        ]),
    ]

    static func matches(_ q: String) -> [(name: String, items: [CatalogItem])] {
        guard !q.isEmpty else { return groups }
        return groups.compactMap { g in
            let hits = g.items.filter { ($0.name + " " + $0.hint).localizedStandardContains(q) }
            return hits.isEmpty ? nil : (g.name, hits)
        }
    }

    /// Ações que fazem sentido dentro de uma sequência ou no toque longo.
    static func simple(allowMulti: Bool) -> [(name: String, items: [CatalogItem])] {
        groups.compactMap { g in
            let items = g.items.filter {
                switch $0.action {
                case .fader, .nowPlaying, .timer, .counter, .clock, .monitor, .disk, .folder, .toggle, .sound: false
                case .multi, .profile, .nextPage, .previousPage, .back: allowMulti
                default: true
                }
            }
            return items.isEmpty ? nil : (g.name, items)
        }
    }
}

/// O que viaja no arrastar e soltar.
enum DragPayload {
    static func slot(_ i: Int) -> String { "vibedeck-slot:\(i)" }
    static func action(_ a: DeckAction) -> String {
        "vibedeck-action:" + ((try? JSONEncoder().encode(a)).map { String(decoding: $0, as: UTF8.self) } ?? "")
    }

    enum Drop: Equatable { case slot(Int), action(DeckAction) }

    static func read(_ s: String) -> Drop {
        if s.hasPrefix("vibedeck-slot:"), let i = Int(s.dropFirst(14)) { return .slot(i) }
        if s.hasPrefix("vibedeck-action:"), let a = try? JSONDecoder().decode(DeckAction.self, from: Data(s.dropFirst(16).utf8)) { return .action(a) }
        return .action(.typeText(s))
    }

    static func read(_ url: URL) -> Drop {
        if url.isFileURL { return .action(url.pathExtension == "app" ? .openApp(path: url.path) : .openPath(url.path)) }
        let s = url.absoluteString
        if s.hasPrefix("vibedeck-") || url.scheme == nil { return read(s.removingPercentEncoding ?? s) }
        return .action(.openURL(s))
    }
}
