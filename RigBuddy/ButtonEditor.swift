import SwiftUI

/// The editor of one button: label, game function, icon, key, tap/hold, colour, size and order.
struct ButtonEditor: View {
    @EnvironmentObject var store: ButtonBoxStore
    @EnvironmentObject var agent: AgentClient
    @Environment(\.dismiss) private var dismiss

    @State var button: BBButton
    let isNew: Bool

    init(button: BBButton, isNew: Bool) {
        _button = State(initialValue: button)
        self.isNew = isNew
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Yazı") {
                    TextField("Buton yazısı", text: $button.label)
                }
                Section("Ne yapsın") {
                    NavigationLink {
                        ActionPicker { a in
                            var b = button
                            ButtonBoxStore.fill(&b, from: a)
                            button = b
                        }
                    } label: {
                        row("İşlev", store.action(button.action)?.label ?? "Yok")
                    }
                    NavigationLink {
                        IconPicker(selected: button.icon) { button.icon = $0 }
                    } label: {
                        HStack {
                            Text("İkon")
                            Spacer()
                            IconView(id: button.icon, color: .secondary).frame(width: 24, height: 24)
                        }
                    }
                    NavigationLink {
                        KeyPicker(current: button.key) { button.key = $0 }
                    } label: {
                        row("Tuş", keyDescription)
                    }
                    Picker("Basış", selection: $button.mode) {
                        Text("Dokun").tag("tap")
                        Text("Basılı tut").tag("hold")
                    }
                    .pickerStyle(.segmented)
                }
                Section("Renk") {
                    HStack(spacing: 12) {
                        ForEach(ButtonBoxStore.colors.indices, id: \.self) { i in
                            Circle()
                                .fill(ButtonBoxStore.colors[i])
                                .frame(width: 32, height: 32)
                                .overlay(Circle().stroke(Color.white, lineWidth: button.color == i ? 3 : 0))
                                .onTapGesture { button.color = i }
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section("Boyut ve sıra") {
                    Stepper("Genişlik: \(button.w) hücre", value: $button.w, in: 1...ButtonBoxStore.maxW)
                    Stepper("Yükseklik: \(button.h) hücre", value: $button.h, in: 1...ButtonBoxStore.maxH)
                    if !isNew {
                        HStack {
                            Button("◀︎ Öne al") { store.move(button, by: -1) }
                            Spacer()
                            Button("Arkaya al ▶︎") { store.move(button, by: 1) }
                        }
                        .buttonStyle(.borderless)
                    }
                }
                if !isNew {
                    Section {
                        Button("Butonu sil", role: .destructive) {
                            store.delete(button)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "Yeni buton" : "Butonu düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        button.label = button.label.trimmingCharacters(in: .whitespaces)
                        store.upsert(button)
                        dismiss()
                    }
                }
            }
        }
    }

    private var keyDescription: String {
        if !button.key.isEmpty { return ButtonBoxStore.keyLabel(button.key) }
        if let g = agent.gameKeys[button.action], !button.action.isEmpty { return ButtonBoxStore.keyLabel(g) + " (oyundan)" }
        return "Tuş yok"
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// The game functions grouped by category, with the key the game has for each.
struct ActionPicker: View {
    @EnvironmentObject var store: ButtonBoxStore
    @EnvironmentObject var agent: AgentClient
    @Environment(\.dismiss) private var dismiss
    let picked: (GameAction) -> Void

    private var groups: [(String, [GameAction])] {
        var order: [String] = []
        var map: [String: [GameAction]] = [:]
        for a in store.actions {
            let c = a.category ?? ""
            if map[c] == nil { order.append(c) }
            map[c, default: []].append(a)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    var body: some View {
        List {
            ForEach(groups, id: \.0) { category, list in
                Section(ButtonBoxStore.categoryNames[category] ?? category) {
                    ForEach(list) { a in
                        Button {
                            picked(a)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                IconView(id: a.iconId, color: .primary).frame(width: 26, height: 26)
                                Text(a.label).foregroundStyle(.primary)
                                Spacer()
                                if let k = agent.gameKeys[a.id] {
                                    Text(ButtonBoxStore.keyLabel(k)).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("İşlev")
    }
}

struct IconPicker: View {
    @Environment(\.dismiss) private var dismiss
    let selected: String
    let picked: (String) -> Void

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 56))], spacing: 12) {
                ForEach(Icons.ids, id: \.self) { id in
                    IconView(id: id, color: id == selected ? .accentColor : .primary)
                        .frame(width: 34, height: 34)
                        .padding(10)
                        .background(Color(white: 0.15), in: RoundedRectangle(cornerRadius: 10))
                        .onTapGesture {
                            picked(id)
                            dismiss()
                        }
                }
            }
            .padding()
        }
        .navigationTitle("İkon")
    }
}

/// Modifiers on top, then the keys by the game's own key names. "Oyunun tuşu" clears the own key.
struct KeyPicker: View {
    @Environment(\.dismiss) private var dismiss
    let picked: (String) -> Void

    private static let mods = ["lshift", "lctrl", "lalt"]
    @State private var on: Set<String>
    @State private var main: String

    init(current: String, picked: @escaping (String) -> Void) {
        self.picked = picked
        let parts = current.split(separator: "+").map(String.init)
        _on = State(initialValue: Set(parts.filter { Self.mods.contains($0) }))
        _main = State(initialValue: parts.last(where: { !Self.mods.contains($0) }) ?? "")
    }

    private var combined: String {
        guard !main.isEmpty else { return "" }
        return (Self.mods.filter { on.contains($0) } + [main]).joined(separator: "+")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(main.isEmpty ? "Bir tuş seç" : ButtonBoxStore.keyLabel(combined))
                    .font(.title2.bold())
                HStack {
                    ForEach(Self.mods, id: \.self) { m in
                        keyChip(ButtonBoxStore.keyLabel(m), selected: on.contains(m)) {
                            if on.contains(m) { on.remove(m) } else { on.insert(m) }
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 58))], spacing: 8) {
                    ForEach(ButtonBoxStore.pickableKeys, id: \.self) { k in
                        keyChip(ButtonBoxStore.keyLabel(k), selected: main == k) { main = k }
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Tuş")
        .toolbar {
            ToolbarItem(placement: .bottomBar) {
                Button("Oyunun tuşunu kullan") {
                    picked("")
                    dismiss()
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Tamam") {
                    picked(combined)
                    dismiss()
                }
                .disabled(main.isEmpty)
            }
        }
    }

    private func keyChip(_ text: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .padding(.horizontal, 6)
                .background(selected ? Color.accentColor : Color(white: 0.17), in: Capsule())
                .foregroundStyle(selected ? Color.black : Color.primary)
        }
        .buttonStyle(.plain)
    }
}
