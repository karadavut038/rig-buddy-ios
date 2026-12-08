import SwiftUI

/// The button box's line icons (icons.json from Rig Buddy Studio): 24x24 units, absolute M / L / C / Z commands only.
enum Icons {
    static let all: [(id: String, path: Path)] = load()
    private static let byId: [String: Path] = Dictionary(all.map { ($0.id, $0.path) }, uniquingKeysWith: { a, _ in a })

    static var ids: [String] { all.map { $0.id } }

    static func path(_ id: String) -> Path {
        byId[id] ?? byId["circle"] ?? Path(ellipseIn: CGRect(x: 4, y: 4, width: 16, height: 16))
    }

    private static func load() -> [(id: String, path: Path)] {
        guard let url = Bundle.main.url(forResource: "icons", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        // JSONSerialization loses the file order: sort by id so the picker is stable
        return root.keys.sorted().map { id in
            var p = Path()
            for d in (root[id] as? [String]) ?? [] { add(&p, d) }
            return (id, p)
        }
    }

    private static let token = try! NSRegularExpression(pattern: "[MLCZ]|-?\\d*\\.?\\d+")

    private static func add(_ path: inout Path, _ d: String) {
        let ns = d as NSString
        let t = token.matches(in: d, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
        func f(_ i: Int) -> CGFloat { i < t.count ? CGFloat(Double(t[i]) ?? 0) : 0 }
        var i = 0
        while i < t.count {
            let cmd = t[i]
            i += 1
            switch cmd {
            case "M":
                path.move(to: CGPoint(x: f(i), y: f(i + 1))); i += 2
            case "L":
                path.addLine(to: CGPoint(x: f(i), y: f(i + 1))); i += 2
            case "C":
                path.addCurve(to: CGPoint(x: f(i + 4), y: f(i + 5)),
                              control1: CGPoint(x: f(i), y: f(i + 1)),
                              control2: CGPoint(x: f(i + 2), y: f(i + 3)))
                i += 6
            case "Z":
                path.closeSubpath()
            default:
                return
            }
        }
    }
}

/// One icon scaled into its frame.
struct IconShape: Shape {
    let id: String

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        let t = CGAffineTransform(translationX: rect.midX - 12 * s, y: rect.midY - 12 * s).scaledBy(x: s, y: s)
        return Icons.path(id).applying(t)
    }
}

struct IconView: View {
    let id: String
    var color: Color = .primary
    var lineWidth: CGFloat = 2.2

    var body: some View {
        IconShape(id: id)
            .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
    }
}
