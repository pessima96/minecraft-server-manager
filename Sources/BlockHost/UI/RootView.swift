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
            Button { store.route = .home } label: {
                HStack(spacing: 10) {
                    IsoBlock(top: Color(hex: 0x6CC04A), side: Color(hex: 0x8A5A35), topStrip: Color(hex: 0x6CC04A), seed: 7)
                        .frame(width: 24, height: 24)
                        .shadow(color: Theme.accent.opacity(0.45), radius: 8)
                    Text("BlockHost").font(.system(size: 15.5, weight: .bold)).tracking(-0.2).foregroundStyle(Theme.text)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
            .padding(.top, 46)
            .padding(.bottom, 26)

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
            .padding(.bottom, 10)

            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(store.servers) { rt in
                        SidebarServerRow(rt: rt, selected: store.route == .server(rt.id))
                            .onTapGesture { store.route = .server(rt.id) }
                    }
                    NewServerRow(selected: store.route == .create) { store.route = .create }
                        .padding(.top, 6)
                }
                .padding(.horizontal, 10)
            }
            .scrollIndicators(.never)

            Spacer(minLength: 0)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            VStack(alignment: .leading, spacing: 10) {
                SidebarActionRow(icon: "gearshape", title: tr("Настройки", "Settings"), selected: store.route == .settings) {
                    store.route = .settings
                }
                HStack {
                    Text("BLOCKHOST " + AppInfo.version).font(.mono(9.5)).tracking(1.2).foregroundStyle(Theme.textMuted.opacity(0.8))
                    Spacer()
                    Text("MACOS").font(.mono(9.5)).tracking(1.2).foregroundStyle(Theme.textMuted.opacity(0.8))
                }
                .padding(.horizontal, 10)
            }
            .padding(10)
            .padding(.bottom, 4)
        }
        .background(
            ZStack(alignment: .top) {
                Theme.sidebar
                RadialGradient(colors: [Theme.accentDeep.opacity(0.16), .clear], center: .topLeading, startRadius: 0, endRadius: 320)
            }
        )
    }
}

struct SidebarServerRow: View {
    let rt: ServerRuntime
    let selected: Bool
    @State private var hover = false

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.radius).fill(Color.white.opacity(selected ? 0.09 : 0.05))
                CoreBlockIcon(core: rt.config.core, size: 26)
            }
            .frame(width: 38, height: 38)
            .overlay(alignment: .bottomTrailing) {
                StatusDot(state: rt.state, size: 9)
                    .padding(2)
                    .background(Circle().fill(Theme.sidebar))
                    .offset(x: 4, y: 4)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(rt.config.name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Group {
                    if rt.state == .running {
                        Text("\(tr("онлайн", "online")) · \(rt.onlinePlayers.count)/\(rt.maxPlayers)".uppercased())
                            .foregroundStyle(Theme.ok)
                    } else if rt.state.isActive || rt.state == .installing {
                        Text(Theme.statusWord(rt.state, installed: rt.config.installed).uppercased())
                            .foregroundStyle(Theme.yellow)
                    } else {
                        Text("\(rt.config.core.displayName) \(rt.config.mcVersion)".uppercased())
                            .foregroundStyle(Theme.textMuted)
                    }
                }
                .font(.mono(9.5))
                .tracking(0.8)
                .lineLimit(1)
            }
            Spacer(minLength: 4)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: Theme.radius)
                .fill(selected ? Theme.sidebarSelected : (hover ? Theme.sidebarHover : .clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radius)
                .strokeBorder(selected ? Color.white.opacity(0.07) : .clear)
        )
        .overlay(alignment: .leading) {
            if selected {
                Rectangle().fill(Theme.accent).frame(width: 3, height: 20)
                    .shadow(color: Theme.accent.opacity(0.8), radius: 6)
                    .offset(x: -10)
            }
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

struct NewServerRow: View {
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(selected || hover ? Theme.accentText : Theme.textSecondary)
                    .frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 3])).foregroundStyle(Theme.border))
                Text(tr("Новый сервер", "New server"))
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(selected || hover ? Theme.text : Theme.textSecondary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(selected ? Theme.sidebarSelected : (hover ? Theme.sidebarHover : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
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
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(selected ? Theme.sidebarSelected : (hover ? Theme.sidebarHover : .clear)))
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
