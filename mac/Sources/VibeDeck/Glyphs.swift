import SwiftUI

/// VibeDeck's own icons: strokes on a 24×24 grid, in SVG path syntax.
/// The Mac draws them and sends the same path to the phone, so both sides look identical.
enum Glyphs {
    private static func dot(_ x: Double, _ y: Double, _ r: Double) -> String {
        "M\(x - r) \(y)A\(r) \(r) 0 0 1 \(x + r) \(y)A\(r) \(r) 0 0 1 \(x - r) \(y)Z"
    }
    private static let speaker = "M4 9.5V14.5H7.5L12 18.5V5.5L7.5 9.5Z"
    private static let micBody = "M9 6A3 3 0 0 1 15 6V11A3 3 0 0 1 9 11ZM5.5 11A6.5 6.5 0 0 0 18.5 11M12 17.5V21M8.5 21H15.5"
    private static let page = "M6 3H14L19 8V21H6ZM14 3V8H19"

    static let all: [(name: String, path: String)] = [
        ("playpause", "M4 6L12 12L4 18ZM16 6V18M20 6V18"),
        ("play", "M7 5L19 12L7 19Z"),
        ("pause", "M8 5V19M16 5V19"),
        ("hand", "M7 13V7.5A1.5 1.5 0 0 1 10 7.5V11M10 11V5A1.5 1.5 0 0 1 13 5V11M13 11V6A1.5 1.5 0 0 1 16 6V12M16 12V9A1.5 1.5 0 0 1 19 9V15A6 6 0 0 1 13 21H12A6 6 0 0 1 7.5 18.5L4.5 14.5A1.5 1.5 0 0 1 7 13"),
        ("next", "M5 6L14 12L5 18ZM18 6V18"),
        ("previous", "M19 6L10 12L19 18ZM6 6V18"),
        ("volume", speaker + "M15.5 9A4.2 4.2 0 0 1 15.5 15M18 6.5A7.8 7.8 0 0 1 18 17.5"),
        ("volumelow", speaker + "M15.5 9A4.2 4.2 0 0 1 15.5 15"),
        ("volumeoff", speaker + "M16 9.5L21 14.5M21 9.5L16 14.5"),
        ("mic", micBody),
        ("micoff", micBody + "M4 4L20 20"),
        ("headphones", "M4 15V12A8 8 0 0 1 20 12V15M4 14H7V20H5.5A1.5 1.5 0 0 1 4 18.5ZM20 14H17V20H18.5A1.5 1.5 0 0 0 20 18.5Z"),
        ("music", "M9 18V6L19 4V16" + dot(6.5, 18, 2.5) + dot(16.5, 16, 2.5)),
        ("sun", dot(12, 12, 4) + "M12 2.5V5M12 19V21.5M2.5 12H5M19 12H21.5M5.3 5.3L7 7M17 17L18.7 18.7M5.3 18.7L7 17M17 7L18.7 5.3"),
        ("sunlow", dot(12, 12, 3.5) + "M12 5V5.6M12 18.4V19M5 12H5.6M18.4 12H19M7 7L7.4 7.4M16.6 16.6L17 17M7 17L7.4 16.6M16.6 7.4L17 7"),
        ("moon", "M20 14.5A8.5 8.5 0 1 1 9.5 4A6.8 6.8 0 0 0 20 14.5Z"),
        ("contrast", dot(12, 12, 8.5) + "M12 3.5V20.5M12 8H19.4M12 12H20.5M12 16H19.4"),
        ("lock", "M6 11H18V20H6ZM8.5 11V7.5A3.5 3.5 0 0 1 15.5 7.5V11M12 14.5V16.5"),
        ("crop", "M4 8V4H8M16 4H20V8M20 16V20H16M8 20H4V16" + dot(12, 12, 3)),
        ("windows", "M3.5 5H13V12H3.5ZM16 7.5H20.5V13H16M8 15V19.5H18V16"),
        ("monitor", "M3.5 5H20.5V16H3.5ZM12 16V20M8 20H16"),
        ("phone", "M7 3H17V21H7ZM11 18H13"),
        ("tv", "M3.5 8H20.5V20H3.5ZM8 3.5L12 8L16 3.5"),
        ("smile", dot(12, 12, 8.5) + "M8.3 14A4.4 4.4 0 0 0 15.7 14M9 9.5V10M15 9.5V10"),
        ("keyboard", "M3 7H21V17H3ZM6.5 10.3H7M10 10.3H10.5M13.5 10.3H14M17 10.3H17.5M8 14H16"),
        ("grid", "M4 4H10V10H4ZM14 4H20V10H14ZM4 14H10V20H4ZM17 14V20M14 17H20"),
        ("globe", dot(12, 12, 8.5) + "M3.5 12H20.5M12 3.5A13 13 0 0 1 12 20.5A13 13 0 0 1 12 3.5Z"),
        ("link", "M10 14L14 10M8.5 11L6 13.5A3.2 3.2 0 0 0 10.5 18L13 15.5M11 8.5L13.5 6A3.2 3.2 0 0 1 18 10.5L15.5 13"),
        ("file", page),
        ("note", page + "M9 12.5H16M9 16.5H14"),
        ("folder", "M3.5 6H9.5L11.5 8.5H20.5V19H3.5Z"),
        ("text", "M5 8V5H19V8M12 5V19M9 19H15"),
        ("pencil", "M4 20L5 15.5L16 4.5L19.5 8L8.5 19ZM13.5 7L17 10.5"),
        ("terminal", "M3.5 5H20.5V19H3.5ZM7 9.5L10 12L7 14.5M12.5 15H16.5"),
        ("code", "M8.5 7L3.5 12L8.5 17M15.5 7L20.5 12L15.5 17M13.5 5L10.5 19"),
        ("branch", dot(7, 5.5, 2) + dot(7, 18.5, 2) + dot(17, 8, 2) + "M7 7.5V16.5M17 10A6 6 0 0 1 11 15H9.5A2.5 2.5 0 0 0 7 16.5"),
        ("bug", "M8 10A4 4 0 0 1 16 10V15A4 4 0 0 1 8 15ZM9.5 6.5L7.5 4M14.5 6.5L16.5 4M8 12.5H3.5M16 12.5H20.5M8.5 17L5 20M15.5 17L19 20M8 9L4.5 7M16 9L19.5 7"),
        ("bolt", "M13 3L5 13.5H11.5L10.5 21L19 10H12.5Z"),
        ("steps", "M4 6H5M9 6H20M4 12H5M9 12H20M4 18H5M9 18H20"),
        ("toggle", "M8 7H16A5 5 0 0 1 16 17H8A5 5 0 0 1 8 7Z" + dot(16, 12, 2.2)),
        ("layers", "M12 4L20.5 8.5L12 13L3.5 8.5ZM4 13L12 17L20 13M4 17L12 21L20 17"),
        ("back", "M9.5 5.5L4 11L9.5 16.5M4 11H14.5A5 5 0 0 1 19.5 16V19"),
        ("left", "M14.5 5L7.5 12L14.5 19"),
        ("right", "M9.5 5L16.5 12L9.5 19"),
        ("timer", dot(12, 13.5, 7.5) + "M12 13.5L15 10.5M9.5 3H14.5M12 3V6"),
        ("clock", dot(12, 12, 8.5) + "M12 7V12L15.5 14"),
        ("hash", "M9.5 4L7.5 20M16.5 4L14.5 20M4.5 9H20M4 15H19.5"),
        ("cpu", "M6.5 6.5H17.5V17.5H6.5ZM10 10H14V14H10ZM9.5 3V6.5M14.5 3V6.5M9.5 17.5V21M14.5 17.5V21M3 9.5H6.5M3 14.5H6.5M17.5 9.5H21M17.5 14.5H21"),
        ("memory", "M3.5 7H20.5V15H3.5ZM7.5 10V12M12 10V12M16.5 10V12M6 15V18M10 15V18M14 15V18M18 15V18"),
        ("disk", "M4 5H20V19H4ZM4 14H20M7.5 16.5H7.6M11 16.5H16.5"),
        ("thermometer", "M10 13.5V5A2 2 0 0 1 14 5V13.5A4 4 0 1 1 10 13.5ZM12 9V16"),
        ("battery", "M3 8H18V16H3ZM21 11V13M6 11V13M9 11V13"),
        ("sliders", "M6 4V9M6 13V20M12 4V13M12 17V20M18 4V6M18 10V20M3.5 11H8.5M9.5 15H14.5M15.5 8H20.5"),
        ("home", "M4 11L12 4L20 11M6 9.5V20H18V9.5M10 20V14.5H14V20"),
        ("mail", "M3.5 6H20.5V18H3.5ZM4 6.5L12 13L20 6.5"),
        ("chat", "M4 5H20V16H11L7 20V16H4ZM8 10.5H8.5M12 10.5H12.5M16 10.5H16.5"),
        ("calendar", "M4 6H20V20H4ZM4 10.5H20M8.5 3.5V7.5M15.5 3.5V7.5M8 14.5H10M14 14.5H16"),
        ("video", "M3.5 7H15V17H3.5ZM15 11L20.5 8V16L15 13"),
        ("camera", "M3.5 7.5H8L9.5 5H14.5L16 7.5H20.5V19H3.5Z" + dot(12, 13, 3.3)),
        ("broadcast", dot(12, 12, 2) + "M7.8 16.2A6 6 0 0 1 7.8 7.8M16.2 7.8A6 6 0 0 1 16.2 16.2M5 19A10 10 0 0 1 5 5M19 5A10 10 0 0 1 19 19"),
        ("record", dot(12, 12, 8.5) + dot(12, 12, 3)),
        ("users", dot(9, 8, 3.2) + "M3 19.5A6 6 0 0 1 15 19.5M15.5 5A3.2 3.2 0 0 1 15.5 11M17 14A6 6 0 0 1 21 19.5"),
        ("gamepad", "M7.5 7H16.5A5 5 0 0 1 21 13L20 17A2.2 2.2 0 0 1 16 17.5L14.5 15H9.5L8 17.5A2.2 2.2 0 0 1 4 17L3 13A5 5 0 0 1 7.5 7ZM8.5 9.5V12.5M7 11H10M15.5 11H16"),
        ("palette", "M12 3.5A8.5 8.5 0 0 0 12 20.5C14 20.5 13.8 18.8 13.3 17.8C12.6 16.2 13.5 15 15 15H17.5A3 3 0 0 0 20.5 12C20.5 7.3 16.7 3.5 12 3.5ZM7.5 12.5V13M9 8.5V9M14.5 8V8.5"),
        ("scissors", dot(6.5, 7, 2.5) + dot(6.5, 17, 2.5) + "M8.7 8.3L20 16.5M8.7 15.7L20 7.5"),
        ("copy", "M8.5 8.5H20V20H8.5ZM15.5 8.5V4H4V15.5H8.5"),
        ("clipboard", "M5.5 5.5H18.5V21H5.5ZM9 3.5H15V7.5H9ZM9 12H15M9 16H13"),
        ("undo", "M8.5 5L4 9.5L8.5 14M4 9.5H14.5A5 5 0 0 1 14.5 19.5H9"),
        ("redo", "M15.5 5L20 9.5L15.5 14M20 9.5H9.5A5 5 0 0 0 9.5 19.5H15"),
        ("save", "M4 4H16.5L20 7.5V20H4ZM8 4V8.5H15V4M7.5 20V13H16.5V20"),
        ("refresh", "M19.5 12A7.5 7.5 0 1 1 17 6.4L19.5 8.7M19.5 4V8.7H14.8"),
        ("download", "M12 4V15M7 10.5L12 15.5L17 10.5M4.5 20H19.5"),
        ("upload", "M12 16V4.5M7 9.5L12 4.5L17 9.5M4.5 20H19.5"),
        ("cloud", "M7 18.5A4.2 4.2 0 0 1 6.6 10.1A5.6 5.6 0 0 1 17.4 10.6A4 4 0 0 1 17 18.5Z"),
        ("search", dot(10.5, 10.5, 6.5) + "M15.5 15.5L20.5 20.5"),
        ("eye", "M2.5 12A11 11 0 0 1 21.5 12A11 11 0 0 1 2.5 12Z" + dot(12, 12, 2.8)),
        ("bell", "M6 16.5V11A6 6 0 0 1 18 11V16.5L19.5 18H4.5ZM10 21H14"),
        ("bookmark", "M6.5 4H17.5V20.5L12 16L6.5 20.5Z"),
        ("star", "M12 3.5L14.6 9L20.5 9.7L16.1 13.8L17.3 19.7L12 16.7L6.7 19.7L7.9 13.8L3.5 9.7L9.4 9Z"),
        ("heart", "M12 20L4.8 12.6A4.5 4.5 0 0 1 11.3 6.4L12 7.2L12.7 6.4A4.5 4.5 0 0 1 19.2 12.6Z"),
        ("flame", "M12 3C13 7 18 9 18 14.5A6 6 0 0 1 6 14.5C6 12 7.5 10.5 8.5 9C9 10.5 10 11 10.5 11C10.5 8 10.5 5.5 12 3Z"),
        ("rocket", "M12 3C15.5 5.5 16.5 9.5 16 15H8C7.5 9.5 8.5 5.5 12 3ZM8 11L4.5 15V18L8 16M16 11L19.5 15V18L16 16M12 18V21.5M12 8.5V10"),
        ("coffee", "M4.5 9H16.5V15A5 5 0 0 1 11.5 20H9.5A5 5 0 0 1 4.5 15ZM16.5 10.5H18A2.5 2.5 0 0 1 18 15.5H16.5M8.5 3.5V5.5M12.5 3.5V5.5"),
        ("trash", "M4.5 6.5H19.5M9 6.5V4H15V6.5M6.5 6.5L7.5 20.5H16.5L17.5 6.5M10.5 10.5V16.5M13.5 10.5V16.5"),
        ("check", "M4.5 12.5L10 18L19.5 7"),
        ("cross", "M6 6L18 18M18 6L6 18"),
        ("plus", "M12 5V19M5 12H19"),
    ]
    private static let byName = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0.path) })
    static func path(_ name: String) -> String { byName[name] ?? byName["star"]! }

    private static var cache: [String: Path] = [:]
    static func shape(_ name: String) -> Path {
        if let p = cache[name] { return p }
        let p = SVGPath.parse(path(name))
        cache[name] = p
        return p
    }
}

struct GlyphView: View {
    var name: String
    var size: CGFloat = 24
    var weight: CGFloat = 1.7

    var body: some View {
        Glyphs.shape(name)
            .applying(CGAffineTransform(scaleX: size / 24, y: size / 24))
            .stroke(style: StrokeStyle(lineWidth: weight * size / 24, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .environment(\.layoutDirection, .leftToRight) // play, next and the like are not mirrored
            .accessibilityHidden(true)
    }
}

/// Subset of SVG path used by the icons: M L H V C A Z, absolute coordinates.
enum SVGPath {
    static func parse(_ d: String) -> Path {
        var path = Path()
        let scanner = Scanner(string: d)
        scanner.charactersToBeSkipped = CharacterSet(charactersIn: " ,")
        let commands = CharacterSet(charactersIn: "MLHVCAZ")
        var cmd: Character = "M"
        var p = CGPoint.zero
        func num() -> CGFloat { CGFloat(scanner.scanDouble() ?? 0) }
        while !scanner.isAtEnd {
            if let c = scanner.scanCharacters(from: commands) {
                for extra in c.dropLast() where extra == "Z" { path.closeSubpath() }
                cmd = c.last!
                if cmd == "Z" { path.closeSubpath(); continue }
            }
            let before = scanner.currentIndex
            switch cmd {
            case "M": p = CGPoint(x: num(), y: num()); path.move(to: p)
            case "L": p = CGPoint(x: num(), y: num()); path.addLine(to: p)
            case "H": p.x = num(); path.addLine(to: p)
            case "V": p.y = num(); path.addLine(to: p)
            case "C":
                let a = CGPoint(x: num(), y: num()), b = CGPoint(x: num(), y: num())
                p = CGPoint(x: num(), y: num())
                path.addCurve(to: p, control1: a, control2: b)
            case "A":
                let r = num(); _ = num(); _ = num()
                let large = num() != 0, sweep = num() != 0
                let end = CGPoint(x: num(), y: num())
                arc(&path, from: p, to: end, radius: r, large: large, sweep: sweep)
                p = end
            default: break
            }
            if scanner.currentIndex == before { break } // invalid input: does not hang
        }
        return path
    }

    private static func arc(_ path: inout Path, from a: CGPoint, to b: CGPoint, radius: CGFloat, large: Bool, sweep: Bool) {
        let dx = b.x - a.x, dy = b.y - a.y
        let d = hypot(dx, dy)
        guard d > 0 else { return }
        let r = max(radius, d / 2)
        let h = sqrt(max(0, r * r - d * d / 4)) * (large == sweep ? -1 : 1)
        let c = CGPoint(x: (a.x + b.x) / 2 - dy / d * h, y: (a.y + b.y) / 2 + dx / d * h)
        let start = atan2(a.y - c.y, a.x - c.x), end = atan2(b.y - c.y, b.x - c.x)
        // In y-down coordinates, SVG sweep=1 is clockwise=false in Path.
        path.addArc(center: c, radius: r, startAngle: .radians(start), endAngle: .radians(end), clockwise: !sweep)
    }
}
