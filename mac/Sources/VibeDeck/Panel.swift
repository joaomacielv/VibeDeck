import AVFoundation
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

enum PanelSide: String, Codable, CaseIterable {
    case top, bottom, left, right
    var name: String { self == .top ? L("Top") : self == .bottom ? L("Bottom") : self == .left ? L("Left") : L("Right") }
    /// The strip crosses the screen horizontally.
    var isRow: Bool { self == .top || self == .bottom }
}

enum PanelBackground: String, Codable, CaseIterable {
    case glow, aurora, waves, video
    var name: String { self == .glow ? L("Vibe glow") : self == .aurora ? L("Aurora") : self == .waves ? L("Waves") : L("Video or GIF") }
}

/// Digital strip: a part of the screen, in each profile, that shows live info over an animated background.
struct DeckPanel: Codable, Equatable {
    static let range = 0.12...0.8
    static let maxItems = 8
    static var presets: [(name: String, share: Double)] { [(L("Slim"), 0.2), (L("Medium"), 0.35), (L("Half"), 0.5), (L("Large"), 0.7)] }

    var on = true
    var side = PanelSide.top
    var share = 0.3 // fraction of the usable screen area
    var background = PanelBackground.aurora
    var media: String?     // hash of the converted video
    var mediaName: String?
    var items: [DeckKey] = [DeckKey(action: .clock), DeckKey(action: .monitor(.cpu)), DeckKey(action: .disk(path: "/")), DeckKey(action: .fader(.volume))]

    static func clamp(_ s: Double) -> Double { min(range.upperBound, max(range.lowerBound, (s * 100).rounded() / 100)) }

    /// Where the divider was dropped (0 to 1 in the usable area) → strip size.
    func share(x: Double, y: Double) -> Double {
        switch side {
        case .top: Self.clamp(y)
        case .bottom: Self.clamp(1 - y)
        case .left: Self.clamp(x)
        case .right: Self.clamp(1 - x)
        }
    }

    /// Lays out the items so each is close to 1.6 wide by 1 tall, without leaving gaps.
    static func columns(_ n: Int, aspect: Double) -> Int {
        guard n > 1 else { return 1 }
        func cost(_ c: Int) -> Double {
            let r = (n + c - 1) / c
            return abs(log(aspect * Double(r) / Double(c) / 1.6)) + 0.35 * Double(r * c - n)
        }
        return (1...n).min { cost($0) < cost($1) } ?? n
    }

    /// In a single row, the song title gets twice the space. Same rule as Panel.kt.
    static func weight(_ a: DeckAction, rows: Int) -> Double { rows == 1 && a == .nowPlaying ? 2.2 : 1 }

    /// The same area, with the content of a collection strip.
    func showing(_ s: DeckStrip?) -> DeckPanel {
        guard let s else { return self }
        var p = self
        (p.items, p.background, p.media, p.mediaName) = (s.items, s.background, s.media, s.mediaName)
        return p
    }

    /// Everything that fits in the strip; page navigation stays on the keys only.
    static func accepts(_ a: DeckAction) -> Bool {
        switch a {
        case .none, .folder, .back, .nextPage, .previousPage: false
        default: true
        }
    }
}

/// How the phone sits in its stand. Applies to all profiles.
enum Posture: String, Codable, CaseIterable {
    case land, port, auto
    var name: String { self == .land ? L("Landscape") : self == .port ? L("Portrait") : L("Auto-rotate") }
}

/// Splits the usable screen between strip and keys. Same split as DeckScreen.kt.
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

/// Converts a video or GIF to a light, silent MP4 that any Android can play.
enum MediaImport {
    nonisolated static let maxSeconds = 30.0, maxBytes = 25_000_000

    nonisolated static func convert(_ url: URL, into folder: URL) async throws -> String {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let tmp = folder.appending(path: "tmp-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: tmp) }
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true { try await image(url, tmp) } else { try await video(url, tmp) }
        let d = try Data(contentsOf: tmp)
        guard d.count <= maxBytes else { throw ActionError(L("The video is too large. Use a shorter clip.")) }
        let hash = SHA256.hash(data: d).prefix(16).map { String(format: "%02x", $0) }.joined()
        let dest = folder.appending(path: hash + ".mp4")
        if !FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.moveItem(at: tmp, to: dest) }
        return hash
    }

    private nonisolated static func video(_ url: URL, _ out: URL) async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw ActionError(L("This file has no video")) }
        let length = min(try await asset.load(.duration), CMTime(seconds: maxSeconds, preferredTimescale: 600))
        let comp = AVMutableComposition()
        guard let t = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw ActionError(L("Couldn’t read the video")) }
        try t.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: track, at: .zero)
        t.preferredTransform = try await track.load(.preferredTransform)
        guard let s = AVAssetExportSession(asset: comp, presetName: AVAssetExportPreset960x540) else { throw ActionError(L("Couldn’t convert the video")) }
        s.outputURL = out
        s.outputFileType = .mp4
        s.shouldOptimizeForNetworkUse = true
        await s.export()
        guard s.status == .completed else { throw s.error ?? ActionError(L("Couldn’t convert the video")) }
    }

    private nonisolated static func image(_ url: URL, _ out: URL) async throws {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let first = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw ActionError(L("Couldn’t read the image")) }
        let big = Double(max(first.width, first.height)), small = Double(min(first.width, first.height))
        let k = big > 960 ? 960 / big : max(1, 160 / small)
        let w = max(2, Int(Double(first.width) * k) / 2 * 2), h = max(2, Int(Double(first.height) * k) / 2 * 2)
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ActionError(L("Couldn’t convert the animation")) }
        writer.startSession(atSourceTime: .zero)
        var at = 0.0
        for i in 0..<CGImageSourceGetCount(src) where at < maxSeconds {
            guard let img = CGImageSourceCreateImageAtIndex(src, i, nil) else { continue }
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var pb: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess, let pb else { throw ActionError(L("Couldn’t convert the animation")) }
            CVPixelBufferLockBaseAddress(pb, [])
            let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)
            ctx?.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx?.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx?.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            CVPixelBufferUnlockBaseAddress(pb, [])
            guard adaptor.append(pb, withPresentationTime: CMTime(seconds: at, preferredTimescale: 600)) else { throw writer.error ?? ActionError(L("Couldn’t convert the animation")) }
            let gif = (CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any])?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? gif?[kCGImagePropertyGIFDelayTime] as? Double ?? 0.1
            at += delay < 0.02 ? 0.1 : delay
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: max(at, 0.5), preferredTimescale: 600))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ActionError(L("Couldn’t convert the animation")) }
    }
}
