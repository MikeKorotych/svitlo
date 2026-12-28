import SwiftUI

// MARK: - Редактор місця

struct PlaceEditor: View {
    /// Тема з оточення: вигляд перемальовується одразу після зміни теми.
    @Environment(\.widgetTheme) private var brandTheme
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var place: Place
    @State private var confirmDelete = false
    @FocusState private var nameFocused: Bool

    private var isNew: Bool { !model.places.contains { $0.id == place.id } }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            // Порядок читання — згори вниз по колонках: назва → область → черга → сповіщення.
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 18) {
                    group("Назва та іконка") { identity }
                    group("Область або місто") {
                        RegionList(selection: $place.regionId)
                    }
                }
                .frame(width: 340)
                VStack(alignment: .leading, spacing: 18) {
                    group("Черга") { queue }
                    group("Сповіщення") {
                        NotificationControls(place: $place, permission: model.notificationsAllowed,
                                             onAllow: { Task { await model.requestNotificationPermission() } })
                    }
                }
                .frame(width: 380)
            }
            .padding(20)
            Divider()
            footer
        }
        .frame(width: 780)
        .background(PaneBackground())
        .onChange(of: place.regionId) { _, id in
            let qs = model.queues(for: id)
            if !qs.contains(place.queue) { place.queue = qs.first ?? "1.1" }
        }
        .onAppear { if isNew { nameFocused = true } }
        .confirmationDialog("Видалити «\(place.name)»?", isPresented: $confirmDelete) {
            Button("Видалити", role: .destructive) {
                model.delete(place)
                dismiss()
            }
            Button("Скасувати", role: .cancel) {}
        } message: {
            Text("Нагадування для цього місця теж зникнуть. Віджети, які його показували, попросять обрати інше.")
        }
    }

    // MARK: Частини

    private var header: some View {
        HStack(spacing: 14) {
            SymbolTile(symbol: place.symbol, color: Brand.accent(brandTheme), size: 44, foreground: Brand.onGlow(brandTheme))
            VStack(alignment: .leading, spacing: 1) {
                Text(place.name.trimmingCharacters(in: .whitespaces).isEmpty ? (isNew ? "Нове місце" : "Місце") : place.name)
                    .font(.title2.weight(.bold)).lineLimit(1)
                Text(place.locationLine).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Назва", text: $place.name, prompt: Text("Дім, Батьки, Дача…"))
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .focused($nameFocused)
                .focusEffectDisabled(false)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: Place.symbols.count), spacing: 6) {
                ForEach(Place.symbols, id: \.self) { s in
                    SymbolChoice(symbol: s, selected: place.symbol == s) { place.symbol = s }
                }
            }
        }
    }

    private var queue: some View {
        VStack(alignment: .leading, spacing: 10) {
            QueueGrid(queues: model.queues(for: place.regionId), selection: $place.queue)
            Footnote("Номер черги є в рахунку за електроенергію або на сайті оператора.\(sourceLine)")
        }
    }

    private var sourceLine: String {
        guard let s = place.region?.sources.first else { return "" }
        return " Графік беремо з \(s.label)."
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if !isNew {
                Button(role: .destructive) { confirmDelete = true } label: {
                    Label("Видалити місце", systemImage: "trash")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Palette.off)
            }
            Spacer()
            Button("Скасувати") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .controlSize(.large)
            Button(isNew ? "Додати місце" : "Зберегти") {
                if place.name.trimmingCharacters(in: .whitespaces).isEmpty { place.name = "Місце" }
                model.save(place)
                dismiss()
            }
            .buttonStyle(GlowButtonStyle())
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func group<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
            Card(padding: 14) { content() }
        }
    }
}

struct SymbolChoice: View {
    /// Тема з оточення: вигляд перемальовується одразу після зміни теми.
    @Environment(\.widgetTheme) private var brandTheme
    let symbol: String
    let selected: Bool
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? AnyShapeStyle(Brand.glow(brandTheme)) : AnyShapeStyle(Color.primary.opacity(hover ? 0.12 : 0.06)))
                .frame(height: 34)
                .overlay(
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(selected ? Brand.onGlow(brandTheme) : Color.primary.opacity(0.8))
                )
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel(symbol)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Вибір області

/// Пошук і список, поділений на міста й області.
struct RegionList: View {
    @Binding var selection: String
    @State private var query = ""

    private var filtered: [Region] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? Regions.all : Regions.all.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        let cities = filtered.filter { !$0.name.contains("область") }
        let oblasts = filtered.filter { $0.name.contains("область") }
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Пошук", text: $query, prompt: Text("Пошук області чи міста")).textFieldStyle(.plain)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        if filtered.isEmpty {
                            Text("Нічого не знайдено").font(.callout).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity).padding(.vertical, 24)
                        }
                        section("Міста", cities)
                        section("Області", oblasts)
                    }
                }
                .frame(height: 178)
                .onAppear { proxy.scrollTo(selection, anchor: .center) }
            }
        }
    }

    @ViewBuilder private func section(_ title: String, _ regions: [Region]) -> some View {
        if !regions.isEmpty {
            Text(title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                .padding(.leading, 8).padding(.top, 6).padding(.bottom, 2)
            ForEach(regions) { r in
                RegionRow(region: r, selected: r.id == selection) { selection = r.id }.id(r.id)
            }
        }
    }
}

struct RegionRow: View {
    /// Тема з оточення: вигляд перемальовується одразу після зміни теми.
    @Environment(\.widgetTheme) private var brandTheme
    let region: Region
    let selected: Bool
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(region.name).fontWeight(selected ? .semibold : .regular)
                Spacer(minLength: 4)
                if region.groupCount > 12 {
                    Text("\(region.groupCount) груп").font(.caption).foregroundStyle(.secondary)
                }
                if selected {
                    Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Brand.accent(brandTheme))
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 27)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(selected ? Brand.accent(brandTheme).opacity(0.16) : Color.primary.opacity(hover ? 0.07 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Вибір черги

/// Сітка чипів: 1.1…6.2 — два ряди великих; 60 київських груп — щільніша сітка з прокруткою.
struct QueueGrid: View {
    let queues: [String]
    @Binding var selection: String

    var body: some View {
        if queues.count <= 12 {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(queues, id: \.self) { q in
                    QueueChip(label: q, selected: q == selection, compact: false) { selection = q }
                }
            }
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 6) {
                        ForEach(queues, id: \.self) { q in
                            QueueChip(label: q, selected: q == selection, compact: true) { selection = q }.id(q)
                        }
                    }
                    .padding(.trailing, 10)
                }
                .frame(height: 138)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.07),
                                             .init(color: .black, location: 0.93), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .onAppear { proxy.scrollTo(selection, anchor: .center) }
            }
        }
    }
}

struct QueueChip: View {
    /// Тема з оточення: вигляд перемальовується одразу після зміни теми.
    @Environment(\.widgetTheme) private var brandTheme
    let label: String
    let selected: Bool
    let compact: Bool
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: compact ? 12.5 : 16, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(selected ? Brand.onGlow(brandTheme) : Color.primary)
                .frame(maxWidth: .infinity)
                .frame(height: compact ? 28 : 38)
                .background(RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                    .fill(selected ? AnyShapeStyle(Brand.glow(brandTheme)) : AnyShapeStyle(Color.primary.opacity(hover ? 0.13 : 0.07))))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel("Черга \(label)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
