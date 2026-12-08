import SwiftUI

/// A game function from actions.json (Rig Buddy Studio's art/buttonbox/actions.json).
struct GameAction: Decodable, Identifiable, Hashable {
    let id: String
    let icon: String?
    let category: String?
    let tr: String?
    let en: String?
    let mode: String?

    var label: String { tr ?? en ?? id }
    var iconId: String { icon ?? "circle" }
    var isHold: Bool { mode == "hold" }
}

struct BBButton: Codable, Identifiable, Equatable {
    var id = UUID()
    var label = ""
    var icon = "circle"
    var key = ""        // own key; empty = follow the game's key for `action`
    var action = ""
    var mode = "tap"    // "tap" or "hold"
    var color = 0       // index into ButtonBoxStore.colors
    var w = 1
    var h = 1

    var isHold: Bool { mode == "hold" }
}

struct BBPage: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var buttons: [BBButton] = []
}

final class ButtonBoxStore: ObservableObject {
    static let maxW = 4, maxH = 3
    static let colors: [Color] = [
        Color(white: 0.17),
        Color(red: 0.18, green: 0.49, blue: 0.20),
        Color(red: 0.78, green: 0.16, blue: 0.16),
        Color(red: 0.94, green: 0.42, blue: 0.0),
        Color(red: 0.08, green: 0.40, blue: 0.75),
        Color(red: 0.42, green: 0.11, blue: 0.60),
    ]

    static let categoryNames: [String: String] = [
        "sound": "Korna", "lights": "Işıklar", "signals": "Sinyaller", "wipers": "Silecekler", "engine": "Motor",
        "brakes": "Frenler", "assist": "Sürüş yardımı", "drive": "Vites ve sürüş", "axles": "Akslar", "view": "Kameralar",
        "cabin": "Kabin", "media": "Radyo ve medya", "navigation": "Navigasyon", "system": "Oyun",
    ]

    /// Ready-made pages: name, then the functions on it (they follow the game's own keys).
    static let templates: [(name: String, ids: [String])] = [
        ("Işıklar", ["hblight", "light", "lightpark", "beacon", "cabinlight", "lighthorn", "flasher4way", "lblinker", "rblinker"]),
        ("Vites ve frenler", ["gearup", "geardown", "geardrive", "gearreverse", "parkingbrake", "trailerbrake", "motorbrake",
                              "retarderup", "retarderdown", "transemi", "diflock", "liftaxle"]),
        ("Kameralar", ["camcycle", "cam1", "cam2", "cam3", "cam4", "cam5", "cam6", "showmirrors"]),
        ("Kabin ve radyo", ["wipers", "wipers0", "wipers1", "wipers2", "winlshadeup", "winlshadedwn", "winrshadeup",
                            "winrshadedwn", "entrdoors", "radiotoggle", "radionext", "radioprev"]),
        ("Sürüş yardımı", ["cruiectrl", "cruiectrlinc", "cruiectrldec", "cruiectrlres", "accmode", "laneassist", "quicksave",
                           "quickload", "tripreset", "pause"]),
    ]

    static let starterIds = ["horn", "hblight", "lblinker", "rblinker", "flasher4way", "wipers", "beacon", "parkingbrake",
                             "engine", "cruiectrl", "diflock", "liftaxle", "camcycle", "retarderup", "retarderdown"]

    @Published var pages: [BBPage] = [] { didSet { save() } }
    @Published var page = 0 { didSet { save() } }
    let actions: [GameAction]

    private static let storageKey = "buttonbox.layout"

    init() {
        if let url = Bundle.main.url(forResource: "actions", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let list = try? JSONDecoder().decode([GameAction].self, from: data) {
            actions = list
        } else {
            actions = []
        }
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode(Saved.self, from: data), !saved.pages.isEmpty {
            pages = saved.pages
            page = min(max(0, saved.page), saved.pages.count - 1)
        } else {
            pages = [BBPage(name: "Sürüş", buttons: Self.starterIds.compactMap { id in action(id).map(Self.button) })]
            page = 0
        }
    }

    private struct Saved: Codable {
        var pages: [BBPage]
        var page: Int
    }

    private func save() {
        guard !pages.isEmpty else { return }
        if let data = try? JSONEncoder().encode(Saved(pages: pages, page: page)) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    func action(_ id: String) -> GameAction? {
        actions.first { $0.id == id }
    }

    static func button(_ a: GameAction) -> BBButton {
        var b = BBButton()
        fill(&b, from: a)
        return b
    }

    static func fill(_ b: inout BBButton, from a: GameAction) {
        b.action = a.id
        b.label = a.label
        b.icon = a.iconId
        b.mode = a.isHold ? "hold" : "tap"
        b.key = ""
    }

    var currentPage: BBPage {
        pages[min(max(0, page), pages.count - 1)]
    }

    func addPage(template: Int?) {
        var p = BBPage(name: "Sayfa \(pages.count + 1)")
        if let template, Self.templates.indices.contains(template) {
            let t = Self.templates[template]
            p.name = t.name
            p.buttons = t.ids.compactMap { action($0).map(Self.button) }
        }
        pages.append(p)
        page = pages.count - 1
    }

    func deletePage(_ index: Int) {
        guard pages.count > 1, pages.indices.contains(index) else { return }
        pages.remove(at: index)
        page = min(page, pages.count - 1)
    }

    func upsert(_ b: BBButton) {
        guard pages.indices.contains(page) else { return }
        if let i = pages[page].buttons.firstIndex(where: { $0.id == b.id }) {
            pages[page].buttons[i] = b
        } else {
            pages[page].buttons.append(b)
        }
    }

    func delete(_ b: BBButton) {
        guard pages.indices.contains(page) else { return }
        pages[page].buttons.removeAll { $0.id == b.id }
    }

    func move(_ b: BBButton, by offset: Int) {
        guard pages.indices.contains(page), let i = pages[page].buttons.firstIndex(where: { $0.id == b.id }) else { return }
        let j = i + offset
        guard pages[page].buttons.indices.contains(j) else { return }
        pages[page].buttons.swapAt(i, j)
    }

    /// The key a button presses: its own, else the one the game has for its function.
    static func key(of b: BBButton, gameKeys: [String: String]) -> String {
        if !b.key.isEmpty { return b.key }
        return b.action.isEmpty ? "" : (gameKeys[b.action] ?? "")
    }

    /// The key name as a key cap shows it.
    static func keyLabel(_ key: String) -> String {
        if key.isEmpty { return "" }
        if key.contains("+") { return key.split(separator: "+").map { keyLabel(String($0)) }.joined(separator: "+") }
        if key.hasPrefix("key"), key.count == 4 { return String(key.dropFirst(3)) }
        if key.hasPrefix("num"), key.count == 4 { return "Num" + key.dropFirst(3) }
        let names: [String: String] = [
            "uarrow": "↑", "darrow": "↓", "larrow": "←", "rarrow": "→", "lbracket": "[", "rbracket": "]", "semicolon": ";",
            "apostrophe": "'", "comma": ",", "period": ".", "slash": "/", "backslash": "\\", "minus": "-", "equal": "=",
            "grave": "`", "numplus": "Num+", "numminus": "Num-", "nummultiply": "Num*", "numslash": "Num/",
            "numenter": "NumEnter", "numperiod": "Num.", "lshift": "Shift", "lctrl": "Ctrl", "lalt": "Alt", "pgup": "PgUp",
            "pgdn": "PgDn", "ins": "Ins", "del": "Del", "esc": "Esc", "backspace": "⌫",
        ]
        if let n = names[key] { return n }
        if key.count == 1 || key.range(of: "^f\\d+$", options: .regularExpression) != nil { return key.uppercased() }
        return key.prefix(1).uppercased() + key.dropFirst()
    }

    static let pickableKeys: [String] = {
        var k: [String] = "abcdefghijklmnopqrstuvwxyz".map { String($0) }
        k += (1...9).map { "key\($0)" } + ["key0"]
        k += (1...12).map { "f\($0)" }
        k += ["space", "enter", "tab", "esc", "backspace", "uarrow", "darrow", "larrow", "rarrow", "home", "end", "pgup", "pgdn",
              "ins", "del", "lbracket", "rbracket", "semicolon", "apostrophe", "comma", "period", "slash", "backslash", "minus",
              "equal", "grave", "num0", "num1", "num2", "num3", "num4", "num5", "num6", "num7", "num8", "num9", "numplus",
              "numminus", "nummultiply", "numslash", "numenter", "numperiod"]
        return k
    }()
}
