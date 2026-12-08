import SwiftUI

/// A station of the game's internet radio list (Documents\Euro Truck Simulator 2\live_streams.sii), in the same order.
struct RadioStation: Identifiable, Hashable {
    let name: String
    let genre: String
    let host: String
    var id: String { name }

    /// The list written to the PC's live_streams.sii; the order must match, because the game steps through it.
    static let all: [RadioStation] = [
        RadioStation(name: "Max FM", genre: "Pop", host: "maxfm.radyotvonline.net"),
        RadioStation(name: "Süper 2 FM", genre: "Pop", host: "streamtheworld"),
        RadioStation(name: "Süper FM", genre: "Pop", host: "streamtheworld"),
        RadioStation(name: "Virgin Radio Türkiye", genre: "Pop", host: "streamtheworld"),
        RadioStation(name: "Metro FM", genre: "Yabancı Pop", host: "streamtheworld"),
        RadioStation(name: "Genç Kral FM", genre: "Türkçe Pop", host: "anadolu.liderhost.com.tr"),
        RadioStation(name: "Kiss Türk", genre: "Türkçe Pop", host: "kiss.radyotvonline.net"),
        RadioStation(name: "Kral Türk FM", genre: "Türkçe Pop", host: "live.radyositesihazir.com"),
        RadioStation(name: "Radio Ava Türkiye", genre: "Türkçe Pop", host: "play.markaradyo.com"),
        RadioStation(name: "Hey Radyo", genre: "Türkçe Pop / Rap", host: "usa4.fastcast4u.com"),
        RadioStation(name: "90'lar Türkçe", genre: "90'lar Pop", host: "37.247.98.8"),
        RadioStation(name: "Durak Türk", genre: "Karışık", host: "live.sinirsizhost.com.tr"),
        RadioStation(name: "Best Slow", genre: "Slow", host: "hepsibest.radyotvonline.net"),
        RadioStation(name: "Hayat Mix Slow", genre: "Slow", host: "radyo.yayin.com.tr"),
        RadioStation(name: "Radyo Slow Time", genre: "Slow", host: "46.20.7.103"),
        RadioStation(name: "Joy Türk", genre: "Slow / Pop", host: "streamtheworld"),
        RadioStation(name: "Arabesk FM", genre: "Arabesk", host: "yayin.radyodurak.com"),
        RadioStation(name: "Damarın Merkezi FM", genre: "Arabesk", host: "canli.arabeskinmerkezi.com"),
        RadioStation(name: "Damar Türk FM", genre: "Arabesk / Damar", host: "live.radyositesihazir.com"),
        RadioStation(name: "Radyo Şiran", genre: "Türkü", host: "live.radyositesihazir.com"),
        RadioStation(name: "Türkülerle Türkiye", genre: "Türkü", host: "37.247.98.8"),
        RadioStation(name: "Yaren FM", genre: "Türkü", host: "yarenfmn.80.yayin.com.tr"),
        RadioStation(name: "Türkiyem FM", genre: "THM", host: "server7.streamserver24.com"),
        RadioStation(name: "Ankara Havaları", genre: "Oyun Havası", host: "37.247.98.8"),
        RadioStation(name: "Deva FM Oyun Havası", genre: "Oyun Havası", host: "radyo.radyoimza.com"),
        RadioStation(name: "Altın Şarkılar", genre: "Nostalji", host: "37.247.98.8"),
        RadioStation(name: "Baba Radyo", genre: "Nostalji", host: "officialbabaradyo.radyotvonline.net"),
        RadioStation(name: "DT Nostalji", genre: "Nostalji", host: "canli.dtnostalji.com.tr"),
        RadioStation(name: "Radyo Eksen", genre: "Rock", host: "eksenwmp.radyotvonline.com"),
        RadioStation(name: "Türk Rock FM", genre: "Rock", host: "yayin5.radyohizmeti.com"),
        RadioStation(name: "Power Dance", genre: "Dans", host: "listen.powerapp.com.tr"),
        RadioStation(name: "NTV Radyo", genre: "Haber", host: "ntvrdwmp.radyotvonline.com"),
        RadioStation(name: "Radyo Trafik İstanbul", genre: "Trafik", host: "37.247.100.118"),
    ]

    /// Genre groups in list order, for sections.
    static var groups: [RadioGroup] {
        let titles: [(String, Set<String>)] = [
            ("Pop", ["Pop", "Yabancı Pop", "Türkçe Pop", "Türkçe Pop / Rap", "90'lar Pop", "Karışık"]),
            ("Slow", ["Slow", "Slow / Pop"]),
            ("Arabesk / Damar", ["Arabesk", "Arabesk / Damar"]),
            ("Türkü / Halk", ["Türkü", "THM", "Oyun Havası"]),
            ("Nostalji", ["Nostalji"]),
            ("Rock / Dans", ["Rock", "Dans"]),
            ("Haber / Trafik", ["Haber", "Trafik"]),
        ]
        return titles
            .map { t in RadioGroup(title: t.0, stations: all.filter { t.1.contains($0.genre) }) }
            .filter { !$0.stations.isEmpty }
    }

    static func find(_ name: String) -> RadioStation? {
        let n = VoiceCommander.normalize(name)
        return all.first { VoiceCommander.normalize($0.name) == n }
    }
}

struct RadioGroup: Identifiable {
    let title: String
    let stations: [RadioStation]
    var id: String { title }
}

/// Switches the in-game radio to a station: the game can only step to the next / previous station, so the tuner
/// counts the steps from the station the PC reports, presses them, and checks the result.
final class RadioTuner: ObservableObject {
    @Published private(set) var target: String?
    @Published var note = ""

    private weak var agent: AgentClient?
    private var attempts = 0
    private var nextId = 200_000
    private var busyUntil = Date.distantPast
    private var timeout: DispatchWorkItem?

    func configure(_ agent: AgentClient) {
        self.agent = agent
    }

    /// Taps the key the game has for a radio function. False when there is no key or no connection.
    @discardableResult
    func press(_ action: String) -> Bool {
        guard let agent else { return false }
        guard agent.connected else {
            note = "PC'ye bağlı değil."
            return false
        }
        let key = agent.gameKeys[action] ?? ""
        guard !key.isEmpty else {
            note = "Oyunda bu radyo işlevine tuş atanmamış (Seçenekler > Tuşlar > Radyo)."
            return false
        }
        let id = nextId
        nextId += 1
        return agent.sendButton(id: id, key: key, down: nil)
    }

    func tune(_ station: RadioStation) {
        guard let agent else { return }
        guard agent.connected else {
            note = "PC'ye bağlı değil."
            return
        }
        target = station.name
        attempts = 0
        note = "\(station.name) açılıyor…"
        if agent.radio == nil || agent.radio?["name"].string.isEmpty == true {
            // Radio off: switch it on, then step once the PC says which station it started with.
            press("radiotoggle")
            busyUntil = Date().addingTimeInterval(1)
            armTimeout(15)
        } else {
            step()
        }
    }

    /// Called whenever the PC reports the radio.
    func radioChanged() {
        guard target != nil, Date() >= busyUntil else { return }
        step()
    }

    private func step() {
        guard let wanted = target, let goal = RadioStation.find(wanted), let agent else { return }
        let currentName = agent.radio?["name"].string ?? ""
        guard !currentName.isEmpty else { return }   // wait for the next report
        let current = RadioStation.find(currentName)
        if let current, current == goal || (attempts > 0 && current.host == goal.host) {
            // Stations on one server can't be told apart by the PC; after a jump, the same server counts as found.
            finish("Çalıyor: \(goal.name)")
            return
        }
        attempts += 1
        if attempts > 4 {
            finish("\(goal.name) açılamadı. Oyundaki radyo listesi telefondakiyle aynı olmayabilir.")
            return
        }
        let list = RadioStation.all
        let n = list.count
        let action: String
        let count: Int
        if let current, let ci = list.firstIndex(of: current), let ti = list.firstIndex(of: goal) {
            let forward = (ti - ci + n) % n
            if forward <= n / 2 {
                action = "radionext"
                count = forward
            } else {
                action = "radioprev"
                count = n - forward
            }
        } else {
            // The game plays something not in our list: step once and look again.
            action = "radionext"
            count = 1
        }
        let gap = 0.35
        for i in 0..<count {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * gap) { [weak self] in
                self?.press(action)
            }
        }
        busyUntil = Date().addingTimeInterval(Double(count) * gap + 3)
        armTimeout(Double(count) * gap + 15)
    }

    private func finish(_ text: String) {
        note = text
        target = nil
        timeout?.cancel()
        timeout = nil
    }

    private func armTimeout(_ seconds: Double) {
        timeout?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let t = self.target else { return }
            self.finish("\(t): oyundan cevap gelmedi. Oyun açık, önde ve radyo internet yayınında mı?")
        }
        timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}

/// The radio tab: what the game plays, the radio keys and the Turkish station list.
struct RadioView: View {
    @EnvironmentObject var agent: AgentClient
    @StateObject private var tuner = RadioTuner()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    nowPlaying
                    controls
                    if !tuner.note.isEmpty {
                        Text(tuner.note)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(RadioStation.groups) { group in
                    Section(group.title) {
                        ForEach(group.stations) { s in
                            stationRow(s)
                        }
                    }
                }
                Section {
                    EmptyView()
                } footer: {
                    Text("İstasyonlar oyunda çalar: PC'de oyunun radyo listesine (live_streams.sii) eklendi. Oyun bir istasyondan ötekine sırayla geçtiği için seçtiğin radyoya birkaç saniyede ulaşır. Aynı sunucudaki radyolar PC'de ayırt edilemeyebilir.")
                }
            }
            .navigationTitle("Radyolar")
        }
        .onAppear {
            tuner.configure(agent)
            agent.loadGameKeys()
        }
        .onChange(of: agent.radioUpdates) { _ in
            tuner.radioChanged()
        }
    }

    private var nowPlaying: some View {
        let r = agent.radio
        let source = r?["source"].string ?? ""
        let name = r?["name"].string ?? ""
        let song = r?["song"].string ?? ""
        let title: String
        if r == nil {
            title = agent.connected ? "Radyo kapalı" : "PC'ye bağlı değil"
        } else if source == "player" {
            title = "Müzik çalar"
        } else {
            title = name.isEmpty ? "Oyun radyosu" : name
        }
        return HStack(spacing: 14) {
            Image(systemName: r == nil ? "radio" : "dot.radiowaves.left.and.right")
                .font(.system(size: 30))
                .foregroundStyle(r == nil ? Color.secondary : Color.accentColor)
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                if !song.isEmpty {
                    Text(song).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                } else if let g = r?["genre"].string, !g.isEmpty {
                    Text(g).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(.vertical, 4)
    }

    private var controls: some View {
        HStack {
            control("power", "radiotoggle")
            Spacer()
            control("backward.end.fill", "radioprev")
            Spacer()
            control("forward.end.fill", "radionext")
            Spacer()
            control("speaker.minus.fill", "radiodown")
            Spacer()
            control("speaker.plus.fill", "radioup")
            Spacer()
            control("star.fill", "radiofav")
        }
        .padding(.vertical, 4)
    }

    private func control(_ symbol: String, _ action: String) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            tuner.note = ""
            tuner.press(action)
        } label: {
            Image(systemName: symbol)
                .font(.title3)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color(white: 0.17)))
        }
        .buttonStyle(.borderless)
    }

    private func stationRow(_ s: RadioStation) -> some View {
        let playing = agent.radio.map { VoiceCommander.normalize($0["name"].string) == VoiceCommander.normalize(s.name) } ?? false
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            tuner.tune(s)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.name).foregroundStyle(Color.primary)
                    Text(s.genre).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if tuner.target == s.name {
                    ProgressView()
                } else if playing {
                    Image(systemName: "speaker.wave.2.fill").foregroundStyle(Color.accentColor)
                }
            }
        }
    }
}
