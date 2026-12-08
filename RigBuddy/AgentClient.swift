import Foundation
import UIKit

/// Client for the PC side of Rig Buddy Studio (pc/agent, port 62843): pairing over HTTP, live telemetry and the
/// button box over a WebSocket. Every published value is changed on the main queue.
final class AgentClient: ObservableObject {
    static let port = 62843

    @Published var host: String = UserDefaults.standard.string(forKey: "host") ?? ""
    @Published private(set) var connected = false
    @Published private(set) var needsPairing = false
    @Published private(set) var telemetry: J?
    @Published private(set) var gameFront: Bool?
    @Published private(set) var gameKeys: [String: String] = [:]
    /// What the in-game radio plays: {name, genre, country, song, source}, nil when it is off.
    @Published private(set) var radio: J?
    /// Counts radio messages, so a view can react even when the station did not change.
    @Published private(set) var radioUpdates = 0
    @Published private(set) var message = ""

    /// The PC's answer to a button press: {"type":"button","id","ok","error"?}.
    var onButtonResult: ((J) -> Void)?

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 6
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()
    private var task: URLSessionWebSocketTask?
    private var running = false
    private var generation = 0

    private var token: String {
        get { UserDefaults.standard.string(forKey: "agentToken") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "agentToken") }
    }

    var hasHost: Bool { !host.trimmingCharacters(in: .whitespaces).isEmpty }

    // MARK: - lifecycle

    /// Saves the address and (re)connects.
    func useHost(_ newHost: String) {
        let h = newHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if h != host { token = "" }   // a token belongs to one PC
        host = h
        UserDefaults.standard.set(h, forKey: "host")
        restart()
    }

    func start() {
        guard hasHost, !running else { return }
        running = true
        checkPairingThenConnect()
    }

    func stop() {
        running = false
        generation += 1
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        connected = false
        telemetry = nil
        gameFront = nil
    }

    func restart() {
        stop()
        start()
    }

    func forgetPairing() {
        token = ""
        restart()
    }

    /// GET /pair tells whether this device has to pair (and whether its token is still known to the PC).
    private func checkPairingThenConnect() {
        generation += 1
        let gen = generation
        message = "PC'ye bağlanılıyor…"
        guard let url = URL(string: "http://\(host):\(Self.port)/pair") else {
            message = "Adres geçersiz."
            return
        }
        session.dataTask(with: authorized(URLRequest(url: url))) { [weak self] data, resp, err in
            DispatchQueue.main.async {
                guard let self, self.running, gen == self.generation else { return }
                if err != nil {
                    self.message = "PC'ye ulaşılamadı. Rig Buddy Studio açık mı, telefon ile PC aynı Wi-Fi'da mı?"
                    self.retryLater(gen)
                    return
                }
                let j = J(data: data)
                if j["required"].bool && !j["paired"].bool {
                    self.needsPairing = true
                    self.message = "PC'deki 6 haneli kodu gir."
                    return
                }
                self.needsPairing = false
                self.connect(gen)
            }
        }.resume()
    }

    private func authorized(_ r: URLRequest) -> URLRequest {
        var req = r
        if !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return req
    }

    private func connect(_ gen: Int) {
        guard running, gen == generation, let url = URL(string: "ws://\(host):\(Self.port)/ws") else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6
        let t = session.webSocketTask(with: authorized(req))
        task = t
        t.resume()
        receive(t, gen)
        // the first send completes once the socket is open: that is our "connected"
        t.send(.string("{\"type\":\"front\"}")) { [weak self] error in
            DispatchQueue.main.async {
                guard let self, gen == self.generation, error == nil else { return }
                self.setConnected()
            }
        }
    }

    private func setConnected() {
        if !connected {
            connected = true
            message = ""
            loadGameKeys()
        }
    }

    private func receive(_ t: URLSessionWebSocketTask, _ gen: Int) {
        t.receive { [weak self] result in
            DispatchQueue.main.async {
                guard let self, gen == self.generation else { return }
                switch result {
                case .success(let msg):
                    self.setConnected()
                    switch msg {
                    case .string(let s): self.handle(s.data(using: .utf8))
                    case .data(let d): self.handle(d)
                    @unknown default: break
                    }
                    self.receive(t, gen)
                case .failure:
                    self.socketFailed(t, gen)
                }
            }
        }
    }

    private func handle(_ data: Data?) {
        let m = J(data: data)
        switch m["type"].string {
        case "telemetry":
            telemetry = m["data"].isNull ? nil : m["data"]
        case "front":
            gameFront = m["front"].optionalBool
        case "button":
            onButtonResult?(m)
        case "radio":
            radio = m["data"].isNull ? nil : m["data"]
            radioUpdates += 1
        default:
            break
        }
    }

    private func socketFailed(_ t: URLSessionWebSocketTask, _ gen: Int) {
        let status = (t.response as? HTTPURLResponse)?.statusCode
        task = nil
        connected = false
        telemetry = nil
        gameFront = nil
        if status == 401 {
            needsPairing = true
            message = "PC bu telefonu tanımıyor. PC'deki 6 haneli kodu gir."
            return
        }
        message = "Bağlantı koptu, yeniden deneniyor…"
        retryLater(gen)
    }

    private func retryLater(_ gen: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.running, gen == self.generation else { return }
            self.checkPairingThenConnect()
        }
    }

    // MARK: - pairing

    /// Trades the 6-digit code shown on the PC for this device's token. The callback gets an error text or nil.
    func pair(code: String, done: @escaping (String?) -> Void) {
        guard let url = URL(string: "http://\(host):\(Self.port)/pair") else {
            done("Adres geçersiz.")
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["code": code, "name": "iOS · " + UIDevice.current.name])
        session.dataTask(with: req) { [weak self] data, resp, err in
            DispatchQueue.main.async {
                guard let self else { return }
                if err != nil {
                    done("PC'ye ulaşılamadı.")
                    return
                }
                let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
                let j = J(data: data)
                let tok = j["token"].string
                if (200..<300).contains(status), !tok.isEmpty {
                    self.token = tok
                    self.needsPairing = false
                    self.restart()
                    done(nil)
                    return
                }
                switch j["error"].string {
                case "locked": done("Çok fazla yanlış deneme. \(max(1, j["retryAfter"].int)) saniye sonra tekrar dene.")
                case "full": done("PC'de eşleşmiş cihaz sınırı dolu. PC'den eski bir cihazı kaldır.")
                case "code": done("Kod yanlış ya da süresi dolmuş. PC'deki güncel kodu gir.")
                default: done("PC hata verdi (\(status)).")
                }
            }
        }.resume()
    }

    // MARK: - button box

    /// The keys the game has for its functions ({function id: key}).
    func loadGameKeys() {
        guard let url = URL(string: "http://\(host):\(Self.port)/controls") else { return }
        session.dataTask(with: authorized(URLRequest(url: url))) { [weak self] data, _, _ in
            let keys = J(data: data)["bindings"].stringMap
            DispatchQueue.main.async {
                if !keys.isEmpty { self?.gameKeys = keys }
            }
        }.resume()
    }

    /// Asks the PC whether the game is in front; the answer updates gameFront.
    func queryFront() {
        guard connected, let t = task else { return }
        t.send(.string("{\"type\":\"front\"}")) { _ in }
    }

    /// Presses (down = true), releases (down = false) or taps (down = nil) a key on the PC. False when not connected.
    @discardableResult
    func sendButton(id: Int, key: String, down: Bool?) -> Bool {
        guard connected, let t = task else { return false }
        var m: [String: Any] = ["type": "button", "id": id, "key": key]
        if let down { m["down"] = down }
        guard let data = try? JSONSerialization.data(withJSONObject: m), let s = String(data: data, encoding: .utf8) else { return false }
        t.send(.string(s)) { _ in }
        return true
    }
}
