import SwiftUI

/// Connection: the PC's address, the pairing code and the state of the link.
struct ConnectView: View {
    @EnvironmentObject var agent: AgentClient
    @State private var address = ""
    @State private var code = ""
    @State private var pairError: String?
    @State private var pairing = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        Circle().fill(agent.connected ? Color.green : (agent.needsPairing ? Color.orange : Color.red))
                            .frame(width: 12, height: 12)
                        Text(agent.connected ? "Bağlı: \(agent.host)" : (agent.needsPairing ? "Eşleştirme gerekiyor" : "Bağlı değil"))
                            .font(.headline)
                    }
                    if !agent.message.isEmpty && !agent.connected {
                        Text(agent.message).font(.footnote).foregroundStyle(.secondary)
                    }
                    if agent.connected {
                        Text(agent.telemetry == nil ? "Oyun henüz veri göndermiyor." : "Oyundan canlı veri geliyor.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    TextField("Örnek: 192.168.1.20", text: $address)
                        .keyboardType(.decimalPad)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(agent.hasHost && address == agent.host ? "Yeniden bağlan" : "Bağlan") {
                        hideKeyboard()
                        agent.useHost(address)
                    }
                    .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
                } header: {
                    Text("PC'nin IP adresi")
                } footer: {
                    Text("PC'de Rig Buddy Studio açık olsun. IP adresi programın ana sayfasında yazar (http://IP:62843/get-app). Telefon ve PC aynı Wi-Fi'da olmalı, Windows'ta ağ türü \"Özel\" olmalı.")
                }

                if agent.needsPairing {
                    Section {
                        TextField("6 haneli kod", text: $code)
                            .keyboardType(.numberPad)
                            .font(.title2.monospacedDigit())
                        Button(pairing ? "Eşleştiriliyor…" : "Eşleştir") {
                            hideKeyboard()
                            pairing = true
                            pairError = nil
                            agent.pair(code: code.filter(\.isNumber)) { error in
                                pairing = false
                                pairError = error
                                if error == nil { code = "" }
                            }
                        }
                        .disabled(pairing || code.filter(\.isNumber).count != 6)
                        if let pairError {
                            Text(pairError).foregroundStyle(.red).font(.footnote)
                        }
                    } header: {
                        Text("Eşleştirme kodu")
                    } footer: {
                        Text("Kod, PC'deki Rig Buddy Studio penceresinde ya da tepsi simgesinin menüsünde görünür. Bir kez girmen yeter.")
                    }
                }

                Section {
                    Button("Eşleştirmeyi sıfırla", role: .destructive) { agent.forgetPairing() }
                        .disabled(!agent.hasHost)
                } footer: {
                    Text("Rig Buddy for iOS, Rig Buddy Studio'nun (Orhan Kökbudak, GPL-3.0) iPhone/iPad istemcisidir. SCS Software ile ilgisi yoktur.")
                }
            }
            .navigationTitle("Bağlantı")
            .onAppear { address = agent.host }
        }
    }

    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
