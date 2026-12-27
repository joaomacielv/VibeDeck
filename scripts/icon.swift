// Desenha o ícone do app do Mac: quatro teclas, uma acesa.
import AppKit
let out = CommandLine.arguments[1]
func c(_ h: Int, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()
    let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(colors: [c(0x5A1E12), c(0x160D0B)])!.draw(in: body, angle: 90)
    body.addClip()
    NSGradient(colors: [c(0xFF6A3D, 0.75), c(0xFF6A3D, 0)])!.draw(fromCenter: NSPoint(x: 655, y: 655), radius: 60, toCenter: NSPoint(x: 655, y: 655), radius: 430, options: [])
    for (x, y, h) in [(237, 525, 0x6B3020), (525, 525, 0xFF7A4A), (237, 237, 0x3B1C15), (525, 237, 0x9A4329)] {
        c(h).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: 262, height: 262), xRadius: 62, yRadius: 62).fill()
    }
    NSGraphicsContext.current?.flushGraphics()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
