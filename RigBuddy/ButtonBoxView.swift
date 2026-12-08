import SwiftUI
import UIKit

/// The size of a button in grid cells, handed to PackLayout.
private struct SpanKey: LayoutValueKey {
    static let defaultValue = CGSize(width: 1, height: 1)
}

/// Buttons in reading order on a grid of equal cells; a button covers w x h cells (same packing as the Android app).
struct PackLayout: Layout {
    var columns: Int
    var cell: CGFloat = 96
    var gap: CGFloat = 10

    private func pack(_ subviews: Subviews) -> [(c: Int, r: Int, w: Int, h: Int)] {
        let cols = max(1, columns)
        var used: [[Bool]] = []
        var out: [(c: Int, r: Int, w: Int, h: Int)] = []
        var cr = 0, cc = 0
        for v in subviews {
            let span = v[SpanKey.self]
            let sw = min(max(1, Int(span.width)), cols), sh = max(1, Int(span.height))
            var r = cr, col = cc
            while true {
                if col + sw > cols {
                    col = 0
                    r += 1
                }
                while used.count < r + sh { used.append(Array(repeating: false, count: cols)) }
                var free = true
                for y in r..<(r + sh) where free {
                    for x in col..<(col + sw) where used[y][x] {
                        free = false
                        break
                    }
                }
                if free { break }
                col += 1
            }
            for y in r..<(r + sh) {
                for x in col..<(col + sw) { used[y][x] = true }
            }
            out.append((col, r, sw, sh))
            cr = r
            cc = col + sw
        }
        return out
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = pack(subviews).map { $0.r + $0.h }.max() ?? 0
        let height = rows == 0 ? 0 : CGFloat(rows) * cell + CGFloat(rows - 1) * gap
        return CGSize(width: proposal.width ?? 360, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cols = max(1, columns)
        let cellW = (bounds.width - CGFloat(cols - 1) * gap) / CGFloat(cols)
        let places = pack(subviews)
        for (i, v) in subviews.enumerated() where i < places.count {
            let p = places[i]
            let w = CGFloat(p.w) * cellW + CGFloat(p.w - 1) * gap
            let h = CGFloat(p.h) * cell + CGFloat(p.h - 1) * gap
            v.place(at: CGPoint(x: bounds.minX + CGFloat(p.c) * (cellW + gap), y: bounds.minY + CGFloat(p.r) * (cell + gap)),
                    anchor: .topLeading, proposal: ProposedViewSize(width: w, height: h))
        }
    }
}

struct ButtonBoxView: View {
    @EnvironmentObject var agent: AgentClient
    @EnvironmentObject var store: ButtonBoxStore
    @Environment(\.scenePhase) private var scenePhase

    @State private var editing = false
    @State private var editingButton: BBButton?
    @State private var renamingPage = false
    @State private var pageName = ""
    @State private var showAddPage = false
    @State private var status = ""
    @State private var nextId = 1
    @State private var held: [UUID: String] = [:]   // hold buttons that are down: button -> key
    @State private var frontPoll: Timer?

    var body: some View {
        VStack(spacing: 10) {
            header
            GeometryReader { geo in
                ScrollView {
                    PackLayout(columns: max(3, min(8, Int(geo.size.width / 112)))) {
                        ForEach(store.currentPage.buttons) { b in
                            cell(b).layoutValue(key: SpanKey.self, value: CGSize(width: b.w, height: b.h))
                        }
                        if editing {
                            addCell.layoutValue(key: SpanKey.self, value: CGSize(width: 1, height: 1))
                        }
                    }
                    .opacity(!editing && agent.gameFront == false ? 0.4 : 1)
                    .padding(.bottom, 12)
                    if store.currentPage.buttons.isEmpty && !editing {
                        Text("Bu sayfa boş. Sağ üstteki Düzenle ile buton ekle.")
                            .foregroundStyle(.secondary)
                            .padding(.top, 20)
                    }
                }
            }
            Text(statusText)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .onAppear(perform: appear)
        .onDisappear(perform: disappear)
        .onChange(of: scenePhase) { phase in
            if phase != .active { releaseAll() }
        }
        .onChange(of: store.page) { _ in releaseAll() }
        .sheet(item: $editingButton) { b in
            ButtonEditor(button: b, isNew: !store.currentPage.buttons.contains { $0.id == b.id })
                .environmentObject(store)
                .environmentObject(agent)
        }
        .confirmationDialog("Yeni sayfa", isPresented: $showAddPage, titleVisibility: .visible) {
            Button("Boş sayfa") { store.addPage(template: nil) }
            ForEach(Array(ButtonBoxStore.templates.enumerated()), id: \.offset) { i, t in
                Button(t.name) { store.addPage(template: i) }
            }
            Button("Vazgeç", role: .cancel) {}
        }
        .alert("Sayfa", isPresented: $renamingPage) {
            TextField("Sayfa adı", text: $pageName)
            Button("Kaydet") {
                let n = pageName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty, store.pages.indices.contains(store.page) { store.pages[store.page].name = n }
            }
            if store.pages.count > 1 {
                Button("Sayfayı sil", role: .destructive) { store.deletePage(store.page) }
            }
            Button("Vazgeç", role: .cancel) {}
        }
    }

    private var statusText: String {
        if editing { return "Butona dokun: düzenle. Kırmızı ! = tuşu yok. Boyut ve sıra düzenleyicide." }
        if !agent.connected { return "PC'ye bağlı değil." }
        if agent.gameFront == false { return "Oyun PC'de önde değil: butonlar oyun öne gelince çalışır." }
        return status
    }

    private var header: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(store.pages.enumerated()), id: \.element.id) { i, p in
                        chip(p.name, on: i == store.page) {
                            if i == store.page && editing {
                                pageName = p.name
                                renamingPage = true
                            } else {
                                store.page = i
                            }
                        }
                    }
                    if editing {
                        chip("+", on: false) { showAddPage = true }
                    }
                }
            }
            MicButton()
            chip(editing ? "Bitti" : "Düzenle", on: editing) {
                releaseAll()
                editing.toggle()
            }
        }
    }

    private func chip(_ text: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(on ? Color.accentColor : Color(white: 0.17), in: Capsule())
                .foregroundStyle(on ? Color.black : Color.primary)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func cell(_ b: BBButton) -> some View {
        let key = ButtonBoxStore.key(of: b, gameKeys: agent.gameKeys)
        let clash = !key.isEmpty && store.currentPage.buttons.contains { $0.id != b.id && ButtonBoxStore.key(of: $0, gameKeys: agent.gameKeys) == key }
        BoxButton(button: b, editing: editing, keyText: key, clash: clash,
                  onEdit: { editingButton = b },
                  onPress: { down in press(b, down: down) })
    }

    private var addCell: some View {
        Button {
            var b = BBButton()
            b.label = "Yeni buton"
            editingButton = b
        } label: {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 2, dash: [6]))
                .overlay(Image(systemName: "plus").font(.title2).foregroundStyle(.secondary))
        }
        .buttonStyle(.plain)
    }

    private func press(_ b: BBButton, down: Bool?) {
        let key = ButtonBoxStore.key(of: b, gameKeys: agent.gameKeys)
        if key.isEmpty {
            status = "Bu butonun tuşu yok: Düzenle'den bir tuş seç ya da oyunda bu işleve tuş ata."
            return
        }
        if down == true { held[b.id] = key }
        if down == false { held[b.id] = nil }
        let id = nextId
        nextId += 1
        if !agent.sendButton(id: id, key: key, down: down) {
            status = "PC'ye bağlı değil."
        }
    }

    private func releaseAll() {
        for (_, key) in held {
            let id = nextId
            nextId += 1
            agent.sendButton(id: id, key: key, down: false)
        }
        held.removeAll()
    }

    private func appear() {
        UIApplication.shared.isIdleTimerDisabled = true
        agent.loadGameKeys()
        agent.onButtonResult = { r in
            if r["ok"].bool {
                status = ""
                return
            }
            let e = r["error"].string
            if e.contains("not in front") { status = "Oyun PC'de önde değil." }
            else if e == "host" { status = "PC tuşa basamadı (Rig Buddy Studio'yu güncelle)." }
            else if e.contains("not allowed") { status = "Bu tuş kombinasyonuna izin verilmiyor." }
            else { status = "PC: \(e)" }
        }
        frontPoll?.invalidate()
        frontPoll = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            agent.queryFront()
        }
        agent.queryFront()
    }

    private func disappear() {
        releaseAll()
        frontPoll?.invalidate()
        frontPoll = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }
}

/// One button of the grid. Tap buttons send one press; hold buttons press on touch down and release on lift.
struct BoxButton: View {
    let button: BBButton
    let editing: Bool
    let keyText: String
    let clash: Bool
    let onEdit: () -> Void
    let onPress: (Bool?) -> Void

    @State private var down = false

    var body: some View {
        if editing {
            face.onTapGesture(perform: onEdit)
        } else {
            face.gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !down else { return }
                        down = true
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onPress(button.isHold ? true : nil)
                    }
                    .onEnded { _ in
                        if down && button.isHold { onPress(false) }
                        down = false
                    }
            )
        }
    }

    private var fill: Color {
        if down { return .accentColor }
        let colors = ButtonBoxStore.colors
        return colors.indices.contains(button.color) ? colors[button.color] : colors[0]
    }

    private var ink: Color {
        down ? .black : (button.color != 0 ? .white : .primary)
    }

    private var face: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                RoundedRectangle(cornerRadius: 16).fill(fill)
                VStack(spacing: 6) {
                    IconView(id: button.icon, color: ink, lineWidth: max(1.6, side / 40))
                        .frame(width: side * 0.42, height: side * 0.42)
                    Text(button.label)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 4)
                }
                if editing {
                    VStack {
                        Text(keyText.isEmpty ? "!" : ButtonBoxStore.keyLabel(keyText) + (clash ? " ⚠︎" : ""))
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(keyText.isEmpty ? Color.red : (clash ? Color.orange : Color.secondary))
                            .padding(.top, 6)
                        Spacer()
                    }
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
    }
}
