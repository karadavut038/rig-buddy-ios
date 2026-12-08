import SwiftUI

@main
struct RigBuddyApp: App {
    @StateObject private var agent = AgentClient()
    @StateObject private var store = ButtonBoxStore()
    @StateObject private var voice = VoiceCommander()
    @StateObject private var tuner = RadioTuner()
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                ButtonBoxView()
                    .tabItem { Label("Butonlar", systemImage: "square.grid.3x3.fill") }
                    .tag(0)
                VehicleView()
                    .tabItem { Label("Araç", systemImage: "gauge.with.dots.needle.67percent") }
                    .tag(1)
                RadioView()
                    .tabItem { Label("Radyo", systemImage: "radio") }
                    .tag(4)
                VoiceView()
                    .tabItem { Label("Ses", systemImage: voice.enabled ? "mic.fill" : "mic") }
                    .tag(3)
                ConnectView()
                    .tabItem { Label("Bağlantı", systemImage: agent.connected ? "wifi" : "wifi.exclamationmark") }
                    .tag(2)
            }
            .environmentObject(agent)
            .environmentObject(store)
            .environmentObject(voice)
            .environmentObject(tuner)
            .tint(Color(red: 1.0, green: 0.72, blue: 0.0))
            .preferredColorScheme(.dark)
            .onChange(of: agent.radioUpdates) { _ in
                tuner.radioChanged()
            }
            .onAppear {
                tuner.configure(agent)
                voice.configure(agent: agent, store: store, tuner: tuner)
                if !agent.hasHost || agent.needsPairing { tab = 2 }
            }
            .onChange(of: agent.needsPairing) { needs in
                if needs { tab = 2 }
            }
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active:
                agent.start()
                voice.resume()
            case .background:
                voice.suspend()
                agent.stop()
            default:
                break
            }
        }
    }
}
