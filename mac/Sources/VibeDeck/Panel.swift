import AVFoundation
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

enum PanelSide: String, Codable, CaseIterable {
    case top, bottom, left, right
    var name: String { self == .top ? "Em cima" : self == .bottom ? "Embaixo" : self == .left ? "Esquerda" : "Direita" }
    /// A faixa atravessa a tela na horizontal.
    var isRow: Bool { self == .top || self == .bottom }
}

enum PanelBackground: String, Codable, CaseIterable {
    case glow, aurora, waves, video
    var name: String { self == .glow ? "Luz da vibe" : self == .aurora ? "Aurora" : self == .waves ? "Ondas" : "Vídeo ou GIF" }
}

/// Faixa digital: uma parte da tela, em cada perfil, que mostra infos ao vivo sobre um fundo animado.
struct DeckPanel: Codable, Equatable {
    static let range = 0.12...0.8
    static let maxItems = 8
    static let presets: [(name: String, share: Double)] = [("Fina", 0.2), ("Média", 0.35), ("Metade", 0.5), ("Grande", 0.7)]

    var on = true
    var side = PanelSide.top
    var share = 0.3 // fração da área útil da tela
    var background = PanelBackground.aurora
    var media: String?     // hash do vídeo já convertido
    var mediaName: String?
    var items: [DeckKey] = [DeckKey(action: .clock), DeckKey(action: .monitor(.cpu)), DeckKey(action: .disk(path: "/")), DeckKey(action: .fader(.volume))]

    static func clamp(_ s: Double) -> Double { min(range.upperBound, max(range.lowerBound, (s * 100).rounded() / 100)) }

    /// Onde a divisória foi solta (0 a 1 na área útil) → tamanho da faixa.
    func share(x: Double, y: Double) -> Double {
        switch side {
        case .top: Self.clamp(y)
        case .bottom: Self.clamp(1 - y)
        case .left: Self.clamp(x)
        case .right: Self.clamp(1 - x)
        }
    }

    /// Distribui os itens para cada um ficar perto de 1,6 de largura por 1 de altura, sem deixar buracos.
    static func columns(_ n: Int, aspect: Double) -> Int {
        guard n > 1 else { return 1 }
        func cost(_ c: Int) -> Double {
            let r = (n + c - 1) / c
            return abs(log(aspect * Double(r) / Double(c) / 1.6)) + 0.35 * Double(r * c - n)
        }
        return (1...n).min { cost($0) < cost($1) } ?? n
    }

    /// Em uma linha só, o nome da música ganha o dobro do espaço. Mesma regra de Panel.kt.
    static func weight(_ a: DeckAction, rows: Int) -> Double { rows == 1 && a == .nowPlaying ? 2.2 : 1 }

    /// A mesma área, com o conteúdo de uma faixa da coleção.
    func showing(_ s: DeckStrip?) -> DeckPanel {
        guard let s else { return self }
        var p = self
        (p.items, p.background, p.media, p.mediaName) = (s.items, s.background, s.media, s.mediaName)
        return p
    }

    /// Tudo o que cabe na faixa; navegação entre páginas fica só nos botões.
    static func accepts(_ a: DeckAction) -> Bool {
        switch a {
        case .none, .folder, .back, .nextPage, .previousPage: false
        default: true
        }
    }
}

/// Como o celular fica no suporte. Vale para todos os perfis.
enum Posture: String, Codable, CaseIterable {
    case land, port, auto
    var name: String { self == .land ? "Deitado" : self == .port ? "Em pé" : "Gira junto" }
}

/// Divide a área útil da tela entre faixa e botões. Mesma divisão de DeckScreen.kt.
struct PanelSplit {
    let panel: CGRect?, grid: CGRect
    init(size: CGSize, panel p: DeckPanel?) {
        guard let p, p.on else { panel = nil; grid = CGRect(origin: .zero, size: size); return }
        let whole = CGRect(origin: .zero, size: size)
        let edge: CGRectEdge = p.side == .top ? .minYEdge : p.side == .bottom ? .maxYEdge : p.side == .left ? .minXEdge : .maxXEdge
        let parts = whole.divided(atDistance: (p.side.isRow ? size.height : size.width) * p.share, from: edge)
        panel = parts.slice
        grid = parts.remainder
    }
}

/// Converte vídeo ou GIF para um MP4 leve e sem som, que qualquer Android toca.
enum MediaImport {
    nonisolated static let maxSeconds = 30.0, maxBytes = 25_000_000

    nonisolated static func convert(_ url: URL, into folder: URL) async throws -> String {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let tmp = folder.appending(path: "tmp-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: tmp) }
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true { try await image(url, tmp) } else { try await video(url, tmp) }
        let d = try Data(contentsOf: tmp)
        guard d.count <= maxBytes else { throw ActionError("O vídeo ficou grande demais. Use um trecho mais curto.") }
        let hash = SHA256.hash(data: d).prefix(16).map { String(format: "%02x", $0) }.joined()
        let dest = folder.appending(path: hash + ".mp4")
        if !FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.moveItem(at: tmp, to: dest) }
        return hash
    }

    private nonisolated static func video(_ url: URL, _ out: URL) async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw ActionError("Este arquivo não tem vídeo") }
        let length = min(try await asset.load(.duration), CMTime(seconds: maxSeconds, preferredTimescale: 600))
        let comp = AVMutableComposition()
        guard let t = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw ActionError("Não consegui ler o vídeo") }
        try t.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: track, at: .zero)
        t.preferredTransform = try await track.load(.preferredTransform)
        guard let s = AVAssetExportSession(asset: comp, presetName: AVAssetExportPreset960x540) else { throw ActionError("Não consegui converter o vídeo") }
        s.outputURL = out
        s.outputFileType = .mp4
        s.shouldOptimizeForNetworkUse = true
        await s.export()
        guard s.status == .completed else { throw s.error ?? ActionError("Não consegui converter o vídeo") }
    }

    private nonisolated static func image(_ url: URL, _ out: URL) async throws {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let first = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw ActionError("Não consegui ler a imagem") }
        let big = Double(max(first.width, first.height)), small = Double(min(first.width, first.height))
        let k = big > 960 ? 960 / big : max(1, 160 / small)
        let w = max(2, Int(Double(first.width) * k) / 2 * 2), h = max(2, Int(Double(first.height) * k) / 2 * 2)
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ActionError("Não consegui converter a animação") }
        writer.startSession(atSourceTime: .zero)
        var at = 0.0
        for i in 0..<CGImageSourceGetCount(src) where at < maxSeconds {
            guard let img = CGImageSourceCreateImageAtIndex(src, i, nil) else { continue }
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var pb: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess, let pb else { throw ActionError("Não consegui converter a animação") }
            CVPixelBufferLockBaseAddress(pb, [])
            let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)
            ctx?.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx?.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx?.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            CVPixelBufferUnlockBaseAddress(pb, [])
            guard adaptor.append(pb, withPresentationTime: CMTime(seconds: at, preferredTimescale: 600)) else { throw writer.error ?? ActionError("Não consegui converter a animação") }
            let gif = (CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any])?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? gif?[kCGImagePropertyGIFDelayTime] as? Double ?? 0.1
            at += delay < 0.02 ? 0.1 : delay
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: max(at, 0.5), preferredTimescale: 600))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ActionError("Não consegui converter a animação") }
    }
}
