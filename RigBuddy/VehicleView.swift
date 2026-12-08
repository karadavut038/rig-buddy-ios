import SwiftUI

/// The trip computer: everything the telemetry tells about the truck, the trailer and the job.
struct VehicleView: View {
    @EnvironmentObject var agent: AgentClient

    var body: some View {
        if let t = agent.telemetry {
            ScrollView {
                VStack(spacing: 14) {
                    titleRow(t)
                    driveCard(t)
                    if !t["job"].isNull {
                        jobCard(t)
                    }
                    engineCard(t["truck"])
                    statusCard(t)
                }
                .padding(14)
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: "gauge.with.dots.needle.33percent").font(.system(size: 48)).foregroundStyle(.secondary)
                Text(agent.connected ? "Oyun veri göndermiyor.\nETS2'yi başlat ve bir sürüşe çık." : "PC'ye bağlı değil.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - cards

    private func titleRow(_ t: J) -> some View {
        let tr = t["truck"]
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(tr["brand"].string + " " + tr["model"].string).font(.title3.bold())
                Spacer()
                Text(tr["plate"].string).foregroundStyle(.secondary)
            }
            if t["paused"].bool {
                Text("Oyun duraklatıldı").font(.footnote.bold()).foregroundStyle(.orange)
            }
        }
    }

    private func driveCard(_ t: J) -> some View {
        let tr = t["truck"]
        let lim = t["navigation"]["speedLimitKph"].double
        let speed = Int(abs(tr["speedKph"].double).rounded())
        let cc = tr["cruise"]
        let cruiseOn = cc["enabled"].bool
        let rpm = tr["rpm"].double
        let rmax: Double = tr["rpmMax"].isNull ? 2500 : max(1, tr["rpmMax"].double)
        let ratio = min(1, rpm / rmax)
        let retLevel = tr["retarder"]["level"].int
        let items: [Chip] = [
            Chip(text: "Motor", on: tr["engineOn"].bool, color: .green),
            Chip(text: "Kontak", on: tr["electricOn"].bool, color: .green),
            Chip(text: "El freni", on: tr["parkingBrake"].bool, color: .red),
            Chip(text: "Motor freni", on: tr["motorBrake"].bool, color: .accentColor),
            Chip(text: retLevel > 0 ? "Retarder \(retLevel)" : "Retarder", on: retLevel > 0, color: .accentColor),
            Chip(text: "Dif. kilidi", on: tr["diffLock"].bool, color: .yellow),
        ]
        return card("Sürüş") {
            HStack(alignment: .center) {
                Text("\(speed)")
                    .font(.system(size: 72, weight: .light, design: .rounded))
                    .monospacedDigit()
                VStack(alignment: .leading, spacing: 6) {
                    Text("km/s").foregroundStyle(.secondary)
                    if lim > 0 {
                        Text("\(Int(lim.rounded()))")
                            .font(.headline)
                            .frame(width: 40, height: 40)
                            .background(Circle().stroke(Color.red, lineWidth: 4))
                    }
                }
                Spacer()
                Text(gearText(tr["gear"].int))
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.accentColor)
            }
            Text(cruiseOn ? "Hız sabitleyici: \(Int(cc["kph"].double.rounded())) km/s" : "Hız sabitleyici kapalı")
                .foregroundStyle(cruiseOn ? Color.green : Color.secondary)
            Text("\(Int(rpm)) d/dk")
            ProgressView(value: ratio).tint(ratio > 0.85 ? Color.red : Color.accentColor)
            chips(items)
        }
    }

    private func jobCard(_ t: J) -> some View {
        let job = t["job"]
        let nav = t["navigation"]
        let currency = t["game"].string == "ats" ? "$" : "€"
        let remaining = "\(Int(nav["distanceKm"].double.rounded())) km · " + duration(nav["timeMin"].double)
        return card("İş") {
            valueRow("Yük", job["cargo"].string + " · " + fmt(job["massT"].double, 1) + " t")
            valueRow("Nereden", job["source"].string)
            valueRow("Nereye", job["destination"].string)
            valueRow("Kalan", remaining)
            valueRow("Kazanç", "\(job["income"].int) " + currency)
            valueRow("Yük hasarı", fmt(job["cargoDamage"].double, 1) + "%", warn: job["cargoDamage"].double > 5)
        }
    }

    private func engineCard(_ tr: J) -> some View {
        let fuel = tr["fuel"]
        let ff = fuel["liters"].double / max(1, fuel["capacity"].double)
        let fuelText = "\(Int(fuel["liters"].double.rounded())) / \(Int(fuel["capacity"].double.rounded())) L"
        let ad = tr["adBlue"]
        let af = ad["liters"].double / max(1, ad["capacity"].double)
        let adText = "\(Int(ad["liters"].double.rounded())) / \(Int(ad["capacity"].double.rounded())) L"
        let air = tr["airPressure"]
        return card("Motor ve yakıt") {
            level("Yakıt", ff, fuelText)
            valueRow("Menzil", "\(Int(fuel["rangeKm"].double.rounded())) km", warn: ff < 0.15)
            valueRow("Ort. tüketim", fmt(fuel["avgLPer100"].double, 1) + " L/100 km")
            level("AdBlue", af, adText)
            valueRow("Su sıcaklığı", "\(Int(tr["waterTemp"]["value"].double.rounded())) °C", warn: tr["waterTemp"]["warning"].bool)
            valueRow("Yağ sıcaklığı", "\(Int(tr["oilTemp"].double.rounded())) °C")
            valueRow("Yağ basıncı", fmt(tr["oilPressure"]["value"].double, 1) + " psi", warn: tr["oilPressure"]["warning"].bool)
            valueRow("Akü", fmt(tr["battery"]["volts"].double, 1) + " V", warn: tr["battery"]["warning"].bool)
            valueRow("Hava basıncı", "\(Int(air["value"].double.rounded())) psi", warn: air["warning"].bool || air["emergency"].bool)
            valueRow("Fren sıcaklığı", "\(Int(tr["brakeTemp"].double.rounded())) °C", warn: tr["brakeTemp"].double > 300)
        }
    }

    private func statusCard(_ t: J) -> some View {
        let tr = t["truck"]
        let d = tr["damage"]
        let trailer = t["trailer"]
        let attached = trailer["attached"].bool
        let l = tr["lights"]
        let items: [Chip] = [
            Chip(text: "Kısa far", on: l["low"].bool, color: .green),
            Chip(text: "Uzun far", on: l["high"].bool, color: .accentColor),
            Chip(text: "Tepe lambası", on: l["beacon"].bool, color: .yellow),
            Chip(text: "Dörtlü", on: l["hazard"].bool, color: .yellow),
            Chip(text: "Silecek", on: tr["wipers"].bool, color: .accentColor),
            Chip(text: "Dorse bağlı", on: attached, color: .green),
        ]
        return card("Durum") {
            damage("Motor", d["engine"].double)
            damage("Şanzıman", d["transmission"].double)
            damage("Kabin", d["cabin"].double)
            damage("Şasi", d["chassis"].double)
            damage("Tekerlekler", d["wheels"].double)
            damage("Dorse", attached ? trailer["damage"]["total"].double : 0)
            valueRow("Kilometre sayacı", "\(Int(tr["odometerKm"].double.rounded())) km")
            chips(items)
        }
    }

    // MARK: - pieces

    private struct Chip {
        let text: String
        let on: Bool
        let color: Color
    }

    private func card<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.bold()).foregroundStyle(.secondary)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 18))
    }

    private func valueRow(_ label: String, _ value: String, warn: Bool = false) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.semibold)
                .foregroundStyle(warn ? Color.red : Color.primary)
                .multilineTextAlignment(.trailing)
        }
    }

    private func level(_ label: String, _ fraction: Double, _ text: String) -> some View {
        let color: Color = fraction < 0.15 ? .red : (fraction < 0.3 ? .yellow : .green)
        return VStack(spacing: 4) {
            valueRow(label, text, warn: fraction < 0.15)
            ProgressView(value: max(0, min(1, fraction))).tint(color)
        }
    }

    private func damage(_ label: String, _ percent: Double) -> some View {
        let color: Color = percent > 30 ? .red : (percent > 10 ? .yellow : .green)
        return VStack(spacing: 4) {
            valueRow(label, fmt(percent, 1) + "%", warn: percent > 30)
            ProgressView(value: max(0, min(1, percent / 100))).tint(color)
        }
    }

    private func chips(_ items: [Chip]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
            ForEach(items.indices, id: \.self) { i in
                chipView(items[i])
            }
        }
    }

    private func chipView(_ c: Chip) -> some View {
        Text(c.text)
            .font(.footnote.bold())
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(c.on ? c.color : Color(white: 0.2), in: RoundedRectangle(cornerRadius: 10))
            .foregroundStyle(c.on ? Color.black : Color.secondary)
    }

    private func gearText(_ g: Int) -> String {
        g > 0 ? "\(g)" : (g < 0 ? "R\(-g)" : "N")
    }

    private func fmt(_ v: Double, _ digits: Int) -> String {
        String(format: "%.\(digits)f", v)
    }

    private func duration(_ minutes: Double) -> String {
        let m = max(0, Int(minutes.rounded()))
        return m >= 60 ? "\(m / 60) sa \(m % 60) dk" : "\(m) dk"
    }
}
