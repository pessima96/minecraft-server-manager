import SwiftUI

enum ServerTab: String, CaseIterable, Identifiable {
    case overview, console, settings, players, content, worlds, network
    var id: String { rawValue }

    func title(_ core: ServerCore) -> String {
        switch self {
        case .overview: return tr("Обзор", "Overview")
        case .console: return tr("Консоль", "Console")
        case .settings: return tr("Настройки", "Settings")
        case .players: return tr("Игроки", "Players")
        case .content: return core.contentKind?.title ?? ""
        case .worlds: return tr("Миры и бэкапы", "Worlds & backups")
        case .network: return tr("Сеть", "Network")
        }
    }
}

struct ServerDetailView: View {
    @Environment(AppStore.self) private var store
    let rt: ServerRuntime
    @State private var tab: ServerTab = .overview

    private var tabs: [ServerTab] {
        ServerTab.allCases.filter { $0 != .content || rt.config.core.contentKind != nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Color.black.opacity(0.4)).frame(height: 1)
            Group {
                switch rt.state {
                case .installing, .installFailed:
                    InstallView(rt: rt)
                default:
                    tabContent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            PlayBar(rt: rt)
        }
        .sheet(isPresented: Binding(get: { rt.needsEULA }, set: { rt.needsEULA = $0 })) {
            EULASheet(rt: rt)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(rt.config.name)
                    .font(.system(size: 24, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(rt.config.subtitle.uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(Theme.textMuted)
                Spacer()
            }
            if !(rt.state == .installing || isInstallFailed) {
                HStack(spacing: 26) {
                    ForEach(tabs) { t in
                        TabButton(title: t.title(rt.config.core), selected: tab == t) { tab = t }
                    }
                    Spacer()
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 30)
        .padding(.bottom, rt.state == .installing || isInstallFailed ? 16 : 0)
        .background(Theme.header)
    }

    private var isInstallFailed: Bool {
        if case .installFailed = rt.state { return true }
        return false
    }

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .overview: OverviewTab(rt: rt, openTab: { tab = $0 })
        case .console: ConsoleTab(rt: rt)
        case .settings: ServerSettingsTab(rt: rt)
        case .players: PlayersTab(rt: rt)
        case .content: ContentTab(rt: rt)
        case .worlds: WorldsTab(rt: rt)
        case .network: NetworkTab(rt: rt)
        }
    }
}

struct TabButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 9) {
                Text(title.uppercased())
                    .font(.system(size: 12.5, weight: .bold))
                    .tracking(0.9)
                    .foregroundStyle(selected || hover ? .white : Theme.textSecondary)
                Rectangle()
                    .fill(selected ? Color.white : (hover ? Theme.textMuted : .clear))
                    .frame(height: 3)
            }
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Нижняя панель с большой кнопкой (как «ИГРАТЬ» в лаунчере)

struct PlayBar: View {
    let rt: ServerRuntime

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 10) {
                StatusDot(state: rt.state, size: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Theme.statusText(rt.state))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                    if rt.state.isActive, let started = rt.startedAt {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text(tr("Аптайм ", "Uptime ") + formatDuration(ctx.date.timeIntervalSince(started)))
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(Theme.textMuted)
                        }
                    } else {
                        Text(rt.config.subtitle).font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            mainButton

            HStack(spacing: 8) {
                if rt.state.isActive {
                    Button { rt.restart() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.mc(.secondary))
                        .help(tr("Перезапустить", "Restart"))
                    Button { rt.forceKill() } label: { Image(systemName: "bolt.slash.fill") }
                        .buttonStyle(.mc(.secondary))
                        .help(tr("Завершить принудительно (без сохранения)", "Force kill (no save)"))
                }
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(rt.onlinePlayers.count) / \(rt.maxPlayers)")
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                    Text(rt.state.isActive ? "RAM \(formatMB(Int(rt.memNowMB))) / \(formatMB(rt.config.maxMemoryMB))" : tr("игроков", "players"))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Theme.textMuted)
                }
                .padding(.leading, 6)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 28)
        .frame(height: 92)
        .background(Theme.panel)
        .overlay(alignment: .top) { Rectangle().fill(Color.black.opacity(0.45)).frame(height: 1) }
    }

    @ViewBuilder
    private var mainButton: some View {
        switch rt.state {
        case .stopped, .crashed:
            Button(tr("Запустить", "Start")) { Task { await rt.start() } }
                .buttonStyle(PlayButtonStyle(kind: .green))
                .disabled(!rt.config.installed)
                .keyboardShortcut(.return, modifiers: .command)
        case .running:
            Button(tr("Остановить", "Stop")) { rt.stop() }
                .buttonStyle(PlayButtonStyle(kind: .red))
        case .starting:
            Button(rt.installStep.isEmpty || rt.startedAt != nil ? tr("Запуск…", "Starting…") : rt.installStep) { rt.stop() }
                .buttonStyle(PlayButtonStyle(kind: .neutral))
                .help(tr("Нажмите, чтобы остановить", "Click to stop"))
        case .stopping:
            Button(tr("Остановка…", "Stopping…")) {}
                .buttonStyle(PlayButtonStyle(kind: .neutral))
                .disabled(true)
        case .installing:
            Button(tr("Установка…", "Installing…")) {}
                .buttonStyle(PlayButtonStyle(kind: .neutral))
                .disabled(true)
        case .installFailed:
            Button(tr("Повторить установку", "Retry install")) { Task { await AppStore.shared.install(rt) } }
                .buttonStyle(PlayButtonStyle(kind: .green))
        }
    }
}

// MARK: - Установка

struct InstallView: View {
    @Environment(AppStore.self) private var store
    let rt: ServerRuntime
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                PixelBanner(seed: rt.config.bannerSeed, biome: rt.config.bannerBiome)
                VStack(alignment: .leading, spacing: 10) {
                    if case .installFailed(let msg) = rt.state {
                        Text(tr("Не удалось установить сервер", "Server installation failed"))
                            .font(.system(size: 22, weight: .heavy)).foregroundStyle(.white)
                        Banner(kind: .error, text: msg).frame(maxWidth: 640)
                        HStack {
                            Button(tr("Повторить", "Retry")) { Task { await store.install(rt) } }.buttonStyle(.mcPrimary)
                            Button(tr("Удалить сервер", "Delete server")) { confirmDelete = true }.buttonStyle(.mcDanger)
                        }
                    } else {
                        Text(tr("Устанавливаем сервер…", "Installing server…"))
                            .font(.system(size: 22, weight: .heavy)).foregroundStyle(.white)
                        Text(rt.installStep).font(.system(size: 13)).foregroundStyle(.white.opacity(0.85))
                        MCProgressBar(value: rt.installProgress).frame(maxWidth: 520)
                    }
                }
                .padding(28)
            }
            .frame(height: 260)
            .clipped()
            ConsoleTextView(rt: rt)
                .background(Theme.console)
        }
        .confirmationDialog(tr("Удалить сервер «\(rt.config.name)»?", "Delete server \"\(rt.config.name)\"?"), isPresented: $confirmDelete) {
            Button(tr("Переместить в Корзину", "Move to Trash"), role: .destructive) { store.deleteServer(rt) }
        }
    }
}

// MARK: - Лицензионное соглашение

struct EULASheet: View {
    let rt: ServerRuntime
    @State private var agree = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Лицензионное соглашение Minecraft", "Minecraft EULA"))
                .font(.system(size: 18, weight: .bold))
            Text(tr("Чтобы запустить сервер, нужно принять Лицензионное соглашение конечного пользователя Minecraft (EULA). Прочитайте его по ссылке ниже.",
                    "To run the server you must accept the Minecraft End User License Agreement (EULA). Please read it via the link below."))
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Link(tr("Открыть EULA (aka.ms/MinecraftEULA)", "Open EULA (aka.ms/MinecraftEULA)"), destination: URL(string: "https://aka.ms/MinecraftEULA")!)
                .foregroundStyle(Theme.blue)
            Toggle(tr("Я прочитал(а) и принимаю EULA", "I have read and accept the EULA"), isOn: $agree)
                .toggleStyle(.checkbox)
            HStack {
                Spacer()
                Button(tr("Отмена", "Cancel")) { rt.needsEULA = false; dismiss() }.buttonStyle(.mc)
                Button(tr("Принять и запустить", "Accept and start")) {
                    try? ServerInstaller.writeEULA(dir: rt.dir)
                    rt.needsEULA = false
                    dismiss()
                    Task { await rt.start() }
                }
                .buttonStyle(.mcPrimary)
                .disabled(!agree)
            }
        }
        .padding(24)
        .frame(width: 460)
        .background(Theme.panel)
    }
}
