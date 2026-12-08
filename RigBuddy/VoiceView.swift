import SwiftUI

/// Voice commands: the microphone switch, what was heard, and the list of phrases.
struct VoiceView: View {
    @EnvironmentObject var voice: VoiceCommander
    @EnvironmentObject var agent: AgentClient
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 14) {
                        MicButton(size: 110)
                        Text(statusText)
                            .font(.headline)
                            .multilineTextAlignment(.center)
                        if !voice.heard.isEmpty {
                            Text("“\(voice.heard)”")
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                        }
                        if !voice.lastCommand.isEmpty {
                            Label(voice.lastCommand, systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                        if !voice.problem.isEmpty {
                            Text(voice.problem)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    Toggle("Komutu sesli onayla", isOn: $voice.spokenFeedback)
                } footer: {
                    Text("Uygulama açık ve ekranda olduğu sürece dinler. Telefonu kilitlersen ya da başka uygulamaya geçersen dinleme durur, geri dönünce kendiliğinden devam eder. Komutu söyleyip kısa bir an sus: yaklaşık yarım saniye sonra tuşa basılır.")
                }
                Section("Söyleyebileceklerin") {
                    ForEach(filtered) { c in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(c.label).font(.subheadline.bold())
                            Text(c.examples.map { "“\($0)”" }.joined(separator: ", "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .searchable(text: $search, prompt: "Komut ara")
            .navigationTitle("Sesli komut")
        }
    }

    private var filtered: [VoiceCommand] {
        let q = VoiceCommander.normalize(search)
        if q.isEmpty { return voice.commands }
        return voice.commands.filter { c in
            VoiceCommander.normalize(c.label).contains(q) || c.phrases.contains { $0.contains(q) }
        }
    }

    private var statusText: String {
        if !voice.enabled { return "Kapalı. Başlatmak için mikrofona dokun." }
        if !voice.listening { return "Başlatılıyor…" }
        if !agent.connected { return "Dinliyorum, ama PC'ye bağlı değil." }
        return "Dinliyorum…"
    }
}

/// Round microphone switch, used on the voice tab and in the button box header.
struct MicButton: View {
    @EnvironmentObject var voice: VoiceCommander
    var size: CGFloat = 36

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            voice.toggle()
        } label: {
            Image(systemName: voice.enabled ? "mic.fill" : "mic.slash.fill")
                .font(.system(size: size * 0.4, weight: .semibold))
                .frame(width: size, height: size)
                .background(Circle().fill(voice.enabled ? (voice.listening ? Color.accentColor : Color.orange) : Color(white: 0.17)))
                .foregroundStyle(voice.enabled ? Color.black : Color.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(voice.enabled ? "Sesli komutu kapat" : "Sesli komutu aç")
    }
}
