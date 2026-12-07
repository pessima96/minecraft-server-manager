import SwiftUI

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(Localizer.self) private var loc

    var body: some View {
        @Bindable var store = store
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: 248)
            Rectangle().fill(Theme.hairline).frame(width: 1)
            ZStack {
                Theme.content
                content
            }
        }
        .background(Theme.content)
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .ignoresSafeArea()
        .id(loc.language) // мгновенная смена языка
        .alert(tr("Ошибка", "Error"), isPresented: Binding(get: { store.alert != nil }, set: { if !$0 { store.alert = nil } })) {
            Button("OK") { store.alert = nil }
        } message: {
            Text(store.alert ?? "")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.route {
        case .home:
            WelcomeView()
        case .create:
            CreateServerView()
        case .settings:
            AppSettingsView()
        case .server(let id):
            if let rt = store.server(id) {
                ServerDetailView(rt: rt).id(rt.id)
            } else {
                WelcomeView()
            }
        }
    }
}

// MARK: - Боковая панель (как список игр в официальном лаунчере)

struct SidebarView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            Button { store.route = .create } label: {
                Label(tr("Новый сервер", "New server"), systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.mcPrimary)
            .help(tr("Создать сервер или импортировать модпак", "Create a server or import a modpack"))
            .padding(.horizontal, 14)
            .padding(.bottom, 24)

            HStack {
                Eyebrow(tr("Серверы", "Servers"), store.servers.isEmpty ? "" : "\(store.servers.count)")
                Spacer()
                let running = store.servers.filter { $0.state == .running }.count
                if running > 0 {
                    Text(tr("\(running) онлайн", "\(running) online").uppercased())
                        .font(.mono(10)).tracking(1.2).foregroundStyle(Theme.ok)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(store.servers) { rt in
                        // Кнопка, а не onTapGesture: так строку видят VoiceOver и клавиатура.
                        Button { store.route = .server(rt.id) } label: {
                            SidebarServerRow(rt: rt, selected: store.route == .server(rt.id))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(rt.config.name)
                        .accessibilityAddTraits(store.route == .server(rt.id) ? .isSelected : [])
                    }
                    if store.servers.isEmpty {
                        Text(tr("Пока пусто. Создайте первый сервер — это пара минут.",
                                "Nothing here yet. Your first server takes a couple of minutes."))
                            .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                    }
                }
                .padding(.horizontal, 8)
            }
            .scrollIndicators(.never)

            Spacer(minLength: 0)
            MacMemoryMeter(allocatedMB: store.servers.filter { $0.state.isActive }.reduce(0) { $0 + $1.config.maxMemoryMB })
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            SidebarActionRow(icon: "gearshape", title: tr("Настройки", "Settings"), selected: store.route == .settings) {
                store.route = .settings
            }
            .padding(8)
        }
        .background(
            ZStack(alignment: .top) {
                Theme.sidebar
                RadialGradient(colors: [Theme.accentDeep.opacity(0.16), .clear], center: .topLeading, startRadius: 0, endRadius: 320)
            }
        )
    }

    private var header: some View {
        Button { store.route = .home } label: {
            HStack(spacing: 10) {
                IsoBlock(top: Color(hex: 0x6CC04A), side: Color(hex: 0x8A5A35), topStrip: Color(hex: 0x6CC04A), seed: 7)
                    .frame(width: 24, height: 24)
                    .shadow(color: Theme.accent.opacity(0.45), radius: 8)
                Text("BlockHost").font(.system(size: 15.5, weight: .bold)).tracking(-0.2).foregroundStyle(Theme.text)
                Spacer()
                Text("v" + AppInfo.version)
                    .font(.mono(9.5)).tracking(0.6).foregroundStyle(Theme.textMuted)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .overlay(Rectangle().strokeBorder(Theme.border))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tr("Главная", "Home"))
        .padding(.horizontal, 20)
        .padding(.top, 46)
        .padding(.bottom, 20)
    }
}

/// Строка сервера: миниатюра его пиксельной обложки с блоком ядра, имя, статус, «лампочка» справа.
struct SidebarServerRow: View {
    let rt: ServerRuntime
    let selected: Bool
    @State private var hover = false

    var body: some View {
        HStack(spacing: 11) {
            ServerThumbnail(config: rt.config, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(rt.config.name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(selected || hover ? Theme.text : Theme.text.opacity(0.88))
                    .lineLimit(1)
                Text(statusText.uppercased())
                    .font(.mono(9.5))
                    .tracking(0.8)
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let led = ledColor {
                Rectangle().fill(led)
                    .frame(width: 7, height: 7)
                    .shadow(color: led.opacity(0.9), radius: 4)
                    .help(Theme.statusWord(rt.state, installed: rt.config.installed))
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .padding(.vertical, 7)
        .background(
            Rectangle().fill(selected ? Theme.panel : (hover ? Theme.sidebarHover : .clear))
        )
        .overlay(Rectangle().strokeBorder(selected ? Color.white.opacity(0.08) : .clear))
        .overlay(alignment: .leading) {
            if selected {
                Rectangle().fill(Theme.accent).frame(width: 3)
                    .shadow(color: Theme.accent.opacity(0.7), radius: 5)
            }
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }

    /// Вторая строка: у выключенного сервера — ядро и версия, иначе — что с ним происходит.
    private var statusText: String {
        switch rt.state {
        case .running:
            return tr("онлайн", "online") + " · \(rt.onlinePlayers.count)/\(rt.maxPlayers)"
        case .installing:
            if let p = rt.installProgress { return tr("установка", "installing") + " \(Int(p * 100))%" }
            return tr("установка", "installing")
        case .stopped where rt.config.installed:
            return "\(rt.config.core.displayName) \(rt.config.mcVersion)"
        default:
            return Theme.statusWord(rt.state, installed: rt.config.installed)
        }
    }

    private var statusColor: Color {
        switch rt.state {
        case .running: return Theme.ok
        case .stopped where rt.config.installed: return Theme.textMuted
        case .installFailed, .crashed: return Theme.red.opacity(0.95)
        default: return Theme.yellow
        }
    }

    /// Лампочка горит, только когда с сервером что-то происходит: выключенные не шумят.
    private var ledColor: Color? {
        switch rt.state {
        case .running: return Theme.ok
        case .starting, .stopping, .installing: return Theme.yellow
        case .installFailed, .crashed: return Theme.red
        case .stopped: return rt.config.installed ? nil : Theme.yellow
        }
    }
}

/// Квадратная миниатюра сервера: кусочек его пиксельной обложки и блок ядра поверх.
struct ServerThumbnail: View {
    let config: ServerConfig
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            PixelBanner(seed: config.bannerSeed, biome: config.bannerBiome, fadeTo: nil, sunX: 0.72)
            CoreBlockIcon(core: config.core, size: size * 0.55)
                .shadow(color: .black.opacity(0.55), radius: 2, x: 0, y: 2)
                .offset(y: size * 0.06)
        }
        .frame(width: size, height: size)
        .clipShape(Rectangle())
        .overlay(Rectangle().strokeBorder(Color.white.opacity(0.10)).padding(1))
        .overlay(Rectangle().strokeBorder(Color.black.opacity(0.6)))
    }
}

/// Память Mac: сколько занято (как «Использовано памяти» в Мониторинге системы) и сколько отдано запущенным серверам.
/// Обновляется раз в 5 секунд, только пока окно на экране.
struct MacMemoryMeter: View {
    let allocatedMB: Int

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { _ in
            let total = Double(ProcessInfo.processInfo.physicalMemory)
            let used = Double(SystemMemory.usedBytes() ?? 0)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(tr("Память Mac", "Mac memory").uppercased())
                        .font(.mono(9.5)).tracking(1.2).foregroundStyle(Theme.textMuted)
                    Spacer()
                    Text(tr("\(gb(used)) из \(gb(total)) ГБ", "\(gb(used)) of \(gb(total)) GB"))
                        .font(.mono(10)).foregroundStyle(Theme.textSecondary).monospacedDigit()
                }
                MCProgressBar(value: total > 0 ? used / total : nil, height: 4)
                if allocatedMB > 0 {
                    Text(tr("Серверам выделено до \(formatMB(allocatedMB))", "Up to \(formatMB(allocatedMB)) given to servers"))
                        .font(.system(size: 10.5)).foregroundStyle(Theme.textMuted)
                }
            }
        }
        .help(tr("Занятая память всего Mac, как в «Мониторинге системы»", "Memory in use on this Mac, as in Activity Monitor"))
    }

    private func gb(_ bytes: Double) -> String {
        let s = String(format: "%.1f", bytes / 1_073_741_824)
        return tr(s.replacingOccurrences(of: ".", with: ","), s)
    }
}

struct SidebarActionRow: View {
    let icon: String
    let title: String
    var selected = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 22)
                    .foregroundStyle(selected ? Theme.accentText : Theme.textSecondary)
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(selected || hover ? Theme.text : Theme.textSecondary)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Rectangle().fill(selected ? Theme.panel : (hover ? Theme.sidebarHover : .clear)))
            .overlay(alignment: .leading) {
                if selected { Rectangle().fill(Theme.accent).frame(width: 3) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Главный экран (герой в духе playhorizon.dev)

struct WelcomeView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                PixelBanner(seed: 42, biome: .dusk, sunX: 0.76)
                    .frame(width: g.size.width, height: g.size.height)
                LinearGradient(colors: [Theme.content.opacity(0.75), Theme.content.opacity(0.1), .clear],
                               startPoint: .leading, endPoint: .trailing)
                Wordmark(text: "blockhost", size: min(170, g.size.width * 0.2))
                    .offset(x: g.size.width - min(170, g.size.width * 0.2) * 5.2, y: g.size.height - min(170, g.size.width * 0.2) * 0.8)

                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("Minecraft: Java Edition", tr("сервер на вашем Mac", "server on your Mac"))
                        .padding(.bottom, 16)
                    Text(tr("Свой сервер Minecraft,", "Your own Minecraft server,"))
                        .font(.display(42)).tracking(-1.2)
                        .foregroundStyle(Theme.text)
                    Text(tr("за пару кликов.", "in a few clicks."))
                        .font(.display(42)).tracking(-1.2)
                        .foregroundStyle(LinearGradient(colors: [Theme.accentText, Theme.accent], startPoint: .leading, endPoint: .trailing))
                        .padding(.bottom, 16)
                    Text(tr("Выберите ядро и версию — BlockHost сам скачает Java и сервер, настроит всё и покажет, как позвать друзей.",
                            "Pick a core and a version — BlockHost downloads Java and the server, sets everything up and shows how to invite friends."))
                        .font(.system(size: 14.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineSpacing(3)
                        .frame(maxWidth: 480, alignment: .leading)
                        .padding(.bottom, 26)
                    HStack(spacing: 12) {
                        Button(tr("Создать сервер", "Create server")) { store.route = .create }
                            .buttonStyle(PlayButtonStyle(kind: .accent, height: 46, minWidth: 200))
                        if let first = store.servers.first {
                            Button(tr("Открыть «\(first.config.name)»", "Open \"\(first.config.name)\"")) { store.route = .server(first.id) }
                                .buttonStyle(.mc(.secondary))
                        }
                    }
                    .padding(.bottom, 14)
                    Eyebrow("Vanilla", "Paper", "Purpur", "Fabric", "Forge", "NeoForge", size: 10)

                    Spacer(minLength: 24)

                    VStack(spacing: 0) {
                        NumberedRow(number: 1, title: tr("Любое ядро и версия", "Any core and version"),
                                    subtitle: tr("Включая снапшоты. Нужная Java скачивается сама.", "Snapshots included. The right Java downloads itself."), divider: false) { EmptyView() }
                        NumberedRow(number: 2, title: tr("Моды, плагины и модпаки", "Mods, plugins and modpacks"),
                                    subtitle: tr("Каталог Modrinth и импорт .mrpack в один клик.", "Modrinth catalog and one-click .mrpack import.")) { EmptyView() }
                        NumberedRow(number: 3, title: tr("Друзья по сети", "Friends online"),
                                    subtitle: tr("Адрес для подключения, проброс порта через UPnP.", "Join address and automatic UPnP port forwarding.")) { EmptyView() }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 6)
                    .frame(maxWidth: 520)
                    .glass()
                }
                .padding(.horizontal, 44)
                .padding(.top, 64)
                .padding(.bottom, 40)

            }
            .clipped()
        }
    }
}

// MARK: - Меню в строке меню

struct MenuBarContent: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if store.servers.isEmpty {
            Text(tr("Нет серверов", "No servers"))
        }
        ForEach(store.servers) { rt in
            Menu {
                if rt.state.canStart && rt.config.installed {
                    Button(tr("Запустить", "Start")) { Task { await rt.start() } }
                }
                if rt.state.isActive {
                    Button(tr("Перезапустить", "Restart")) { rt.restart() }
                    Button(tr("Остановить", "Stop")) { rt.stop() }
                }
                Divider()
                Button(tr("Открыть", "Open")) {
                    store.route = .server(rt.id)
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
            } label: {
                Text("\(rt.state == .running ? "●" : "○") \(rt.config.name) — \(Theme.statusText(rt.state))")
            }
        }
        Divider()
        Button(tr("Открыть BlockHost", "Open BlockHost")) {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button(tr("Выйти", "Quit")) { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
