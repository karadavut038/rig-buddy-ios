import Foundation
import Speech
import AVFoundation
import UIKit

/// One spoken command: a game function and the Turkish phrases that trigger it.
struct VoiceCommand: Identifiable {
    let id: String          // action id from actions.json
    let label: String
    let examples: [String]  // as shown to the user
    let phrases: [String]   // normalized, matched against what was heard
}

/// Listens with the iPhone's Turkish speech recognition and presses the matching game key on the PC.
final class VoiceCommander: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var enabled = false
    @Published private(set) var listening = false
    @Published private(set) var heard = ""
    @Published private(set) var lastCommand = ""
    @Published private(set) var problem = ""
    @Published private(set) var commands: [VoiceCommand] = []
    @Published var spokenFeedback: Bool = UserDefaults.standard.bool(forKey: "voice.feedback") {
        didSet { UserDefaults.standard.set(spokenFeedback, forKey: "voice.feedback") }
    }

    private weak var agent: AgentClient?
    private weak var store: ButtonBoxStore?
    private weak var tuner: RadioTuner?
    private static let stationPrefix = "station:"

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "tr-TR"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var tapInstalled = false
    private var generation = 0
    private var pending: DispatchWorkItem?
    private var recycleTimer: Timer?
    private var failures = 0
    private var nextId = 100_000
    private var speaking = false
    private let synth = AVSpeechSynthesizer()
    private var contextual: [String] = []

    override init() {
        super.init()
        synth.delegate = self
    }

    // MARK: - setup

    func configure(agent: AgentClient, store: ButtonBoxStore, tuner: RadioTuner) {
        self.agent = agent
        self.store = store
        self.tuner = tuner
        guard commands.isEmpty else { return }
        var list: [VoiceCommand] = []
        var context: [String] = []
        for a in store.actions {
            var raw: [String] = Self.extra[a.id] ?? []
            if !raw.contains(a.label), !Self.extraOnly.contains(a.id) { raw.append(a.label) }
            var seen = Set<String>()
            var phrases: [String] = []
            for r in raw {
                let n = Self.normalize(r)
                if n.count >= 3, !seen.contains(n) {
                    seen.insert(n)
                    phrases.append(n)
                }
            }
            if phrases.isEmpty { continue }
            list.append(VoiceCommand(id: a.id, label: a.label, examples: raw, phrases: phrases))
            context.append(contentsOf: (Self.extra[a.id] ?? []).prefix(1))
        }
        // Saying a station's name tunes the in-game radio to it.
        for s in RadioStation.all {
            let full = Self.normalize(s.name)
            var phrases = [full]
            for short in [full.hasSuffix(" fm") ? String(full.dropLast(3)) : "",
                          full.hasPrefix("radyo ") ? String(full.dropFirst(6)) : ""] where short.count >= 5 {
                phrases.append(short)
            }
            list.append(VoiceCommand(id: Self.stationPrefix + s.name, label: "Radyo: \(s.name)",
                                     examples: [s.name, "\(s.name) aç"], phrases: phrases))
            context.append(s.name)
        }
        commands = list
        contextual = Array(context.prefix(100))
    }

    // MARK: - on / off

    func toggle() {
        if enabled { stop() } else { start() }
    }

    func start() {
        enabled = true
        problem = ""
        lastCommand = ""
        agent?.loadGameKeys()
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard self.enabled else { return }
                guard status == .authorized else {
                    self.fail("Konuşma tanıma izni yok. iPhone Ayarlar > Rig Buddy > Konuşma Tanıma'yı aç.")
                    return
                }
                AVAudioSession.sharedInstance().requestRecordPermission { ok in
                    DispatchQueue.main.async {
                        guard self.enabled else { return }
                        guard ok else {
                            self.fail("Mikrofon izni yok. iPhone Ayarlar > Rig Buddy > Mikrofon'u aç.")
                            return
                        }
                        self.begin()
                    }
                }
            }
        }
    }

    func stop() {
        enabled = false
        stopAudio()
        listening = false
        heard = ""
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// App went to the background: stop the microphone but remember that listening was on.
    func suspend() {
        guard enabled else { return }
        stopAudio()
        listening = false
    }

    /// App came back: listen again if it was on.
    func resume() {
        guard enabled, !listening else { return }
        begin()
    }

    private func fail(_ text: String) {
        problem = text
        stop()
    }

    // MARK: - recognition

    private func begin() {
        guard enabled else { return }
        stopAudio()
        guard let recognizer else {
            fail("Bu iPhone'da Türkçe konuşma tanıma yok.")
            return
        }
        guard recognizer.isAvailable else {
            problem = "Türkçe konuşma tanıma şu an hazır değil (internet bağlantısını kontrol et). Tekrar deneniyor…"
            restart(after: 3)
            return
        }
        generation += 1
        let gen = generation

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement,
                                    options: [.mixWithOthers, .defaultToSpeaker, .allowBluetooth])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            fail("Mikrofon açılamadı: \(error.localizedDescription)")
            return
        }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .confirmation
        req.contextualStrings = contextual
        request = req

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            fail("Mikrofon bulunamadı.")
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak req] buffer, _ in
            req?.append(buffer)
        }
        tapInstalled = true
        engine.prepare()
        do {
            try engine.start()
        } catch {
            fail("Mikrofon başlatılamadı: \(error.localizedDescription)")
            return
        }

        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async { self?.onResult(result, error, gen) }
        }
        listening = true
        // Apple ends a recognition after about a minute; start a fresh one before that.
        recycleTimer = Timer.scheduledTimer(withTimeInterval: 50, repeats: false) { [weak self] _ in
            self?.restart(after: 0)
        }
    }

    private func stopAudio() {
        pending?.cancel()
        pending = nil
        recycleTimer?.invalidate()
        recycleTimer = nil
        task?.cancel()
        task = nil
        request?.endAudio()
        request = nil
        if engine.isRunning { engine.stop() }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
    }

    private func restart(after seconds: Double) {
        guard enabled else { return }
        generation += 1
        let gen = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.enabled, gen == self.generation, !self.speaking else { return }
            self.begin()
        }
    }

    private func onResult(_ result: SFSpeechRecognitionResult?, _ error: Error?, _ gen: Int) {
        guard gen == generation else { return }
        if let result {
            failures = 0
            problem = ""
            let text = result.bestTranscription.formattedString
            heard = text
            pending?.cancel()
            if result.isFinal {
                evaluate(text)
                restart(after: 0.2)
                return
            }
            // Wait for a short pause so "motor" does not fire before "motor freni" is finished.
            let work = DispatchWorkItem { [weak self] in
                guard let self, gen == self.generation else { return }
                if self.evaluate(text) { self.restart(after: 0.1) }
            }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
            return
        }
        if error != nil {
            failures += 1
            restart(after: failures > 3 ? 3 : 0.5)
        }
    }

    // MARK: - matching

    /// Finds the longest known phrase in what was heard and runs it. True when a command ran.
    @discardableResult
    private func evaluate(_ text: String) -> Bool {
        guard !speaking else { return false }
        let words = Self.normalize(text).split(separator: " ").map(String.init)
        var best: VoiceCommand?
        var bestLength = 0
        for c in commands {
            for p in c.phrases where p.count > bestLength && Self.contains(words, phrase: p) {
                best = c
                bestLength = p.count
            }
        }
        guard let cmd = best else { return false }
        run(cmd)
        return true
    }

    /// True when the phrase's words appear in a row, each as the start of a heard word, so Turkish suffixes still match
    /// ("sesi kıs" matches "sesini kıs", "el freni" matches "el frenini").
    static func contains(_ words: [String], phrase: String) -> Bool {
        let p = phrase.split(separator: " ").map(String.init)
        guard !p.isEmpty, words.count >= p.count else { return false }
        for start in 0...(words.count - p.count) {
            var ok = true
            for j in 0..<p.count where !words[start + j].hasPrefix(p[j]) {
                ok = false
                break
            }
            if ok { return true }
        }
        return false
    }

    private func keyFor(_ action: String) -> String {
        if let store {
            for page in store.pages {
                for b in page.buttons where b.action == action && !b.key.isEmpty {
                    return b.key
                }
            }
        }
        return agent?.gameKeys[action] ?? ""
    }

    private func run(_ cmd: VoiceCommand) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        guard let agent else { return }
        if cmd.id.hasPrefix(Self.stationPrefix) {
            let name = String(cmd.id.dropFirst(Self.stationPrefix.count))
            guard let station = RadioStation.find(name), let tuner else { return }
            guard agent.connected else {
                lastCommand = "PC'ye bağlı değil"
                return
            }
            tuner.tune(station)
            lastCommand = cmd.label
            if spokenFeedback { say(station.name) }
            return
        }
        let key = keyFor(cmd.id)
        guard !key.isEmpty else {
            lastCommand = "\(cmd.label): oyunda bu işleve tuş atanmamış"
            return
        }
        let hold = store?.action(cmd.id)?.isHold ?? false
        let id = nextId
        nextId += 1
        if hold {
            guard agent.sendButton(id: id, key: key, down: true) else {
                lastCommand = "PC'ye bağlı değil"
                return
            }
            let releaseId = nextId
            nextId += 1
            let duration = cmd.id == "ignitionstrt" ? 1.5 : 0.6
            DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
                agent.sendButton(id: releaseId, key: key, down: false)
            }
        } else {
            guard agent.sendButton(id: id, key: key, down: nil) else {
                lastCommand = "PC'ye bağlı değil"
                return
            }
        }
        lastCommand = cmd.label
        if spokenFeedback { say(cmd.label) }
    }

    // MARK: - spoken confirmation

    private func say(_ text: String) {
        speaking = true
        stopAudio()
        listening = false
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "tr-TR")
        u.rate = 0.52
        synth.speak(u)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            self.speaking = false
            self.restart(after: 0.2)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            self.speaking = false
            self.restart(after: 0.2)
        }
    }

    // MARK: - text

    /// Lowercase Turkish, without diacritics or punctuation, single spaces.
    static func normalize(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "+", with: " artı ")
            .replacingOccurrences(of: "−", with: " eksi ")
        t = t.lowercased(with: Locale(identifier: "tr_TR"))
        let fold: [Character: Character] = ["ç": "c", "ğ": "g", "ı": "i", "ö": "o", "ş": "s", "ü": "u", "â": "a", "î": "i", "û": "u"]
        let chars: [Character] = t.map { c in
            let f = fold[c] ?? c
            return (f.isLetter || f.isNumber) ? f : " "
        }
        return String(chars).split(separator: " ").joined(separator: " ")
    }

    /// Functions whose bare name is too short or too broad to trigger them ("Radyo" would catch "radyo sesini kıs").
    static let extraOnly: Set<String> = ["radio"]

    /// Extra ways to say each function, on top of its own name.
    static let extra: [String: [String]] = [
        "horn": ["korna", "korna çal", "kornaya bas"],
        "airhorn": ["havalı korna", "tren kornası", "büyük korna"],
        "lighthorn": ["selektör", "selektör yap", "selektör ver"],
        "lighton": ["farları aç", "far aç", "ışıkları aç", "farları yak"],
        "lightoff": ["farları kapat", "far kapat", "ışıkları kapat", "farları söndür"],
        "light": ["far değiştir", "farları değiştir"],
        "lightpark": ["park lambası", "park ışığı"],
        "hblight": ["uzun far", "uzunları", "uzun farları"],
        "beacon": ["tepe lambası", "çakar", "çakarları", "sarı lamba"],
        "cabinlight": ["kabin ışığı", "iç ışık", "tavan ışığı"],
        "flasher4way": ["dörtlü", "dörtlüler", "dörtlüleri", "dörtlü flaşör"],
        "lblinker": ["sol sinyal", "sola sinyal", "sol sinyali"],
        "rblinker": ["sağ sinyal", "sağa sinyal", "sağ sinyali"],
        "wipers": ["silecek", "silecekleri", "silecekler"],
        "wipers0": ["silecek kapat", "silecekleri kapat", "silecek kapalı", "silecekleri durdur"],
        "wipers1": ["silecek bir", "silecek 1"],
        "wipers2": ["silecek iki", "silecek 2"],
        "wipers3": ["silecek üç", "silecek 3"],
        "wipers4": ["silecek dört", "silecek 4"],
        "wipersback": ["silecek geri"],
        "engine": ["motoru çalıştır", "motoru kapat", "motoru aç", "motoru durdur", "motor çalıştır"],
        "ignitionstrt": ["marş", "marşa bas"],
        "parkingbrake": ["el freni", "el frenini", "park freni"],
        "trailerbrake": ["römork freni", "dorse freni"],
        "motorbrake": ["motor freni", "motor frenini"],
        "retarder0": ["retarder sıfır", "retarder kapat", "retarderi kapat"],
        "retarder1": ["retarder bir", "retarder 1"],
        "retarder2": ["retarder iki", "retarder 2"],
        "retarder3": ["retarder üç", "retarder 3"],
        "retarder4": ["retarder dört", "retarder 4"],
        "retarder5": ["retarder beş", "retarder 5"],
        "retarderup": ["retarder artır", "retarder arttır", "retarder yükselt"],
        "retarderdown": ["retarder azalt", "retarder düşür"],
        "cruiectrl": ["hız sabitleyici", "sabitleyici", "kruz", "kruz kontrol", "cruise"],
        "cruiectrlinc": ["kruz artır", "kruz arttır", "kruz yükselt", "sabitleyici artır", "hızı artır"],
        "cruiectrldec": ["kruz azalt", "kruz düşür", "sabitleyici azalt", "hızı azalt"],
        "cruiectrlres": ["kruz devam", "sabitleyici devam"],
        "laneassist": ["şerit asistanı", "şerit takip", "şerit takibi"],
        "gearup": ["vites yükselt", "vites yukarı", "vites artır", "vites arttır"],
        "geardown": ["vites düşür", "vites aşağı", "vites azalt"],
        "geardrive": ["ileri vites", "drive"],
        "gearreverse": ["geri vites", "ters vites", "geri vitese al"],
        "diflock": ["diferansiyel kilidi", "dif kilidi", "diferansiyel"],
        "liftaxle": ["aks kaldır", "aksı kaldır", "aksı indir", "aks indir"],
        "liftaxlet": ["römork aksı", "dorse aksı"],
        "suspreset": ["süspansiyon sıfırla", "süspansiyonu sıfırla"],
        "camcycle": ["kamera değiştir", "kamerayı değiştir", "sonraki kamera"],
        "cam1": ["kamera bir", "kamera 1", "kabin kamerası", "iç kamera"],
        "cam2": ["kamera iki", "kamera 2", "dış kamera"],
        "cam3": ["kamera üç", "kamera 3"],
        "cam4": ["kamera dört", "kamera 4"],
        "cam5": ["kamera beş", "kamera 5"],
        "cam6": ["kamera altı", "kamera 6"],
        "cam7": ["kamera yedi", "kamera 7"],
        "cam8": ["kamera sekiz", "kamera 8"],
        "showmirrors": ["aynaları göster", "aynalar"],
        "entrdoors": ["kapıları aç", "kapıları kapat", "kapıyı aç", "kapıyı kapat"],
        "radio": ["radyo ekranı", "radyo menüsü", "radyo listesi"],
        "radiotoggle": ["radyoyu aç", "radyoyu kapat", "radyo aç", "radyo kapat", "radyo çal", "radyoyu çal",
                        "radyo başlat", "radyoyu başlat", "radyoyu durdur", "müzik çal", "müziği aç", "müziği kapat"],
        "radionext": ["sonraki istasyon", "sonraki kanal", "kanal değiştir", "radyo ileri", "sonraki radyo",
                      "istasyon değiştir", "radyo değiştir"],
        "radioprev": ["önceki istasyon", "önceki kanal", "radyo geri", "önceki radyo"],
        "radioup": ["sesi aç", "sesi artır", "sesi arttır", "sesi yükselt", "radyo sesi artır", "radyo sesi aç",
                    "radyo sesi yükselt", "sesi biraz aç"],
        "radiodown": ["sesi kıs", "sesi azalt", "sesi düşür", "radyo sesi azalt", "radyo sesi kıs",
                      "radyo sesi düşür", "sesi biraz kıs"],
        "radiofav": ["favori istasyon", "favori radyo"],
        "navmap": ["haritayı aç", "haritayı kapat", "harita"],
        "mapzoom_in": ["haritayı yakınlaştır", "yakınlaştır"],
        "mapzoom_out": ["haritayı uzaklaştır", "uzaklaştır"],
        "parking_cams": ["park kamerası", "park kameraları", "geri görüş kamerası"],
        "quicksave": ["hızlı kaydet", "oyunu kaydet"],
        "quickload": ["hızlı yükle"],
        "quickpark": ["hızlı park", "otomatik park"],
        "pause": ["oyunu durdur", "oyunu duraklat", "duraklat"],
        "tripreset": ["yolculuğu sıfırla", "yol sayacını sıfırla"],
        "showhud": ["göstergeleri göster", "göstergeleri gizle"],
    ]
}
