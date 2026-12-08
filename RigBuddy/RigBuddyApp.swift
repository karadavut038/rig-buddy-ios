import SwiftUI

@main
struct RigBuddyApp: App {
    @StateObject private var agent = AgentClient()
    @StateObject private var store = ButtonBoxStore()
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
                ConnectView()
                    .tabItem { Label("Bağlantı", systemImage: agent.connected ? "wifi" : "wifi.exclamationmark") }
                    .tag(2)
            }
            .environmentObject(agent)
            .environmentObject(store)
            .tint(Color(red: 1.0, green: 0.72, blue: 0.0))
            .preferredColorScheme(.dark)
            .onAppear {
                if !agent.hasHost || agent.needsPairing { tab = 2 }
            }
            .onChange(of: agent.needsPairing) { needs in
                if needs { tab = 2 }
            }
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active: agent.start()
            case .background: agent.stop()
            default: break
            }
        }
    }
}
