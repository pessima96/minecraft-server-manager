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

    private var installing: Bool {
        if case .installing = rt.state { return true }
        if case .installFailed = rt.state { return true }
        return false
    }

    /// Обложка на весь экран — только на «Обзоре», как ключ-арт на вкладке «Играть» официального лаунчера.
    private var fullArt: Bool { tab == .overview && !installing }

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .top) {
                PixelBanner(seed: rt.config.bannerSeed, biome: rt.config.bannerBiome)
                    .frame(width: g.size.width, height: fullArt ? g.size.height : 190)
                    .opacity(fullArt ? 1 : 0.55)
                    .frame(maxHeight: .infinity, alignment: .top)
                if fullArt {
                    // Затемнение под текстом слева, чтобы его не «съедало» солнце.
                    LinearGradient(colors: [Theme.content.opacity(0.78), Theme.content.opacity(0.35), .clear],
                                   startPoint: .leading, endPoint: UnitPoint(x: 0.75, y: 0.5))
                        .allowsHitTesting(false)
                }
                LinearGradient(colors: [Color.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 150)
                    .allowsHitTesting(false)

                VStack(spacing: 0) {
                    header
                    Group {
                        if installing {
                            InstallView(rt: rt)
                        } else {
                            tabContent
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(fullArt || installing ? Color.clear : Theme.content)
                    PlayBar(rt: rt)
                }
            }
        }
        .sheet(isPresented: Binding(get: { rt.needsEULA }, set: { rt.needsEULA = $0 })) {
            EULASheet(rt: rt)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                ServerIconView(dir: rt.dir, core: rt.config.core)
                    .frame(width: 44, height: 44)
                    .padding(5)
                    .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Color.black.opacity(0.35)))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Color.white.opacity(0.1)))
                VStack(alignment: .leading, spacing: 5) {
                    Eyebrow(rt.config.modpackName ?? "", rt.config.core.displayName, rt.config.mcVersion,
                            highlight: Theme.statusWord(rt.state, installed: rt.config.installed),
                            color: Theme.statusWordColor(rt.state, installed: rt.config.installed))
                    Text(rt.config.name)
                        .font(.display(26)).tracking(-0.6)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .shadow(color: .black.opacity(0.35), radius: 8)
                }
                Spacer()
                Button { store.open(rt.dir) } label: { Image(systemName: "folder") }
                    .buttonStyle(.mc(.secondary))
                    .help(tr("Открыть папку сервера", "Open server folder"))
            }
            if !installing {
                TabStrip {
                    ForEach(tabs) { t in
                        PillTab(title: t.title(rt.config.core), selected: tab == t) {
                            withAnimation(.easeOut(duration: 0.15)) { tab = t }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 34)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .bottom) {
            if !fullArt && !installing { Rectangle().fill(Theme.hairline).frame(height: 1) }
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .overview: OverviewTab(rt: rt, openTab: { t in withAnimation(.easeOut(duration: 0.15)) { tab = t } })
        case .console: ConsoleTab(rt: rt)
        case .settings: ServerSettingsTab(rt: rt)
        case .players: PlayersTab(rt: rt)
        case .content: ContentTab(rt: rt)
        case .worlds: WorldsTab(rt: rt)
        case .network: NetworkTab(rt: rt)
        }
    }
}

/// Вкладка с подчёркиванием (используется в мастере создания).
struct TabButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        PillTab(title: title, selected: selected, action: action)
    }
}

// MARK: - Нижняя панель с большой кнопкой (как «ИГРАТЬ» в официальном лаунчере)

struct PlayBar: View {
    let rt: ServerRuntime

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 12) {
                StatusDot(state: rt.state, size: 10)
                VStack(alignment: .leading, spacing: 3) {
                    Text(Theme.statusText(rt.state))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    if rt.state.isActive, let started = rt.startedAt {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text((tr("аптайм ", "uptime ") + formatDuration(ctx.date.timeIntervalSince(started))).uppercased())
                                .font(.mono(10)).tracking(1)
                                .foregroundStyle(Theme.textMuted)
                        }
                    } else {
                        Text("\(rt.config.core.displayName) \(rt.config.mcVersion) · Java \(rt.config.javaMajor)".uppercased())
                            .font(.mono(10)).tracking(1)
                            .foregroundStyle(Theme.textMuted)
                            .lineLimit(1)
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
                    Button { rt.forceKill() } label: { Image(systemName: "bolt.slash") }
                        .buttonStyle(.mc(.secondary))
                        .help(tr("Завершить принудительно (без сохранения)", "Force kill (no save)"))
                }
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(rt.onlinePlayers.count) / \(rt.maxPlayers)")
                        .font(.system(size: 14, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.text)
                    Text((rt.state.isActive ? "RAM \(formatMB(Int(rt.memNowMB))) / \(formatMB(rt.config.maxMemoryMB))" : tr("игроков", "players")).uppercased())
                        .font(.mono(10)).tracking(1)
                        .foregroundStyle(Theme.textMuted)
                }
                .padding(.leading, 6)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 28)
        .frame(height: 86)
        .background(Theme.sidebar.opacity(0.9))
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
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
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                if case .installFailed(let msg) = rt.state {
                    Text(tr("Не удалось установить сервер", "Server installation failed"))
                        .font(.display(30)).tracking(-0.8).foregroundStyle(Theme.text)
                    Banner(kind: .error, text: msg).frame(maxWidth: 640)
                    HStack {
                        Button(tr("Повторить", "Retry")) { Task { await store.install(rt) } }.buttonStyle(.mcPrimary)
                        Button(tr("Удалить сервер", "Delete server")) { confirmDelete = true }.buttonStyle(.mcDanger)
                    }
                } else {
                    Text(tr("Устанавливаем сервер…", "Installing server…"))
                        .font(.display(30)).tracking(-0.8).foregroundStyle(Theme.text)
                    Text(rt.installStep).font(.system(size: 13.5)).foregroundStyle(Theme.textSecondary)
                    HStack(spacing: 12) {
                        MCProgressBar(value: rt.installProgress).frame(maxWidth: 520)
                        if let p = rt.installProgress {
                            Text(String(format: "%.0f%%", p * 100)).font(.mono(11)).foregroundStyle(Theme.textMuted)
                        }
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 70)
            .padding(.bottom, 24)

            ConsoleTextView(rt: rt)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.hairline))
                .padding(.horizontal, 28)
                .padding(.bottom, 20)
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
                .foregroundStyle(Theme.link)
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
        .tint(Theme.accent)
    }
}
