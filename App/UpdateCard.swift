import SwiftUI

/// Нова версія: картка над місцями в панелі рядка меню.
struct UpdateCard: View {
    @ObservedObject var updater: Updater
    let release: Release
    @State private var isOpen = CommandLine.arguments.contains("--news")
    @Environment(\.widgetTheme) private var brandTheme
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 34, height: 34).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).fontWeight(.semibold)
                    line.font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 4)
                controls
            }
            if isOpen, updater.stage == .waiting { news }
        }
        .font(.callout)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.accent(brandTheme).opacity(0.1))
    }

    private var title: String {
        switch updater.stage {
        case .waiting: return "Версія \(release.version)"
        case .downloading: return "Завантажую \(release.version)"
        case .installing: return "Встановлюю \(release.version)"
        case .failed: return "Не вдалося оновити"
        }
    }

    @ViewBuilder private var line: some View {
        switch updater.stage {
        case .waiting:
            if release.news.isEmpty {
                Link("Що нового", destination: AppLinks.releases)
            } else {
                Button { withAnimation(.snappy(duration: 0.25)) { isOpen.toggle() } } label: {
                    HStack(spacing: 4) {
                        Text("Що нового")
                        Image(systemName: "chevron.down").imageScale(.small).rotationEffect(.degrees(isOpen ? 180 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        case .downloading(let done): ProgressView(value: done ?? 0).tint(Brand.accent(brandTheme)).controlSize(.small).padding(.top, 3)
        case .installing: Text("Програма перезапуститься сама.")
        case .failed(let why): Text(why).help(why)
        }
    }

    @ViewBuilder private var controls: some View {
        switch updater.stage {
        case .waiting:
            Button("Пізніше") { updater.later() }.buttonStyle(.plain).foregroundStyle(.secondary)
            Button("Оновити") { updater.install() }.buttonStyle(GlowButtonStyle())
        case .downloading(let done): Text(done.map { "\(Int(($0 * 100).rounded()))%" } ?? "").monospacedDigit().fontWeight(.semibold)
        case .installing: ProgressView().controlSize(.small)
        case .failed:
            Button("Завантажити") { openURL(AppLinks.releases) }.buttonStyle(.plain).foregroundStyle(.secondary)
            Button("Ще раз") { updater.install() }.buttonStyle(GlowButtonStyle())
        }
    }

    private var news: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(release.news, id: \.self) { text in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•").foregroundStyle(.secondary)
                    Text(text).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.leading, 44)
    }
}

/// Налаштування про нові версії.
struct UpdateSection: View {
    @ObservedObject var updater: Updater
    @Environment(\.widgetTheme) private var brandTheme

    var body: some View {
        Section {
            SettingRow(symbol: "arrow.down.circle.fill", color: Palette.on, title: "Версія \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")",
                       subtitle: updater.release.map { "Вийшла \($0.version)" } ?? updater.answer) {
                HStack(spacing: 8) {
                    if updater.isLooking { ProgressView().controlSize(.mini) }
                    if updater.release != nil {
                        Button("Оновити") { updater.install() }.disabled(updater.isBusy)
                    } else {
                        Button("Перевірити") { updater.look(byHand: true) }.disabled(updater.isLooking)
                    }
                }
            }
            SettingRow(symbol: "bell.badge.fill", color: Palette.maybe, title: "Повідомляти про нові версії") {
                Toggle("", isOn: $updater.looksByItself).labelsHidden().toggleStyle(.switch).tint(Brand.toggle(brandTheme))
            }
            SettingRow(symbol: "wand.and.stars", color: Color(red: 0.16, green: 0.50, blue: 0.56), title: "Встановлювати їх без запитань") {
                Toggle("", isOn: $updater.installsByItself).labelsHidden().toggleStyle(.switch).tint(Brand.toggle(brandTheme))
            }
            .disabled(!updater.looksByItself)
        } header: {
            Text("Оновлення")
        }
    }
}
