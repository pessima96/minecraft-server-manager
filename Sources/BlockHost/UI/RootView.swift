import SwiftUI

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(Localizer.self) private var loc

    var body: some View {
        @Bindable var store = store
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: 252)
            Rectangle().fill(Color.black.opacity(0.5)).frame(width: 1)
            ZStack {
                Theme.content
                content
            }
        }
        .background(Theme.content)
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

// MARK: - Боковая панель

struct SidebarView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                IsoBlock(top: Color(hex: 0x5FA83A), side: Color(hex: 0x8A5A35), topStrip: Color(hex: 0x5FA83A), seed: 7)
                    .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text("BlockHost").font(.system(size: 17, weight: .heavy)).foregroundStyle(.white)
                    Text(tr("Менеджер серверов", "Server manager")).font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 44)
            .padding(.bottom, 22)

            SectionLabel(text: tr("Серверы", "Servers"))
                .padding(.horizontal, 18)
                .padding(.bottom, 8)

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(store.servers) { rt in
                        SidebarServerRow(rt: rt, selected: store.route == .server(rt.id))
                            .onTapGesture { store.route = .server(rt.id) }
                    }
                    SidebarActionRow(icon: "plus", title: tr("Новый сервер", "New server"), selected: store.route == .create) {
                        store.route = .create
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 8)
            }
            .scrollIndicators(.never)

            Spacer(minLength: 0)
            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
            VStack(spacing: 2) {
                SidebarActionRow(icon: "gearshape.fill", title: tr("Настройки", "Settings"), selected: store.route == .settings) {
                    store.route = .settings
                }
            }
            .padding(8)
        }
        .background(Theme.sidebar)
    }
}

struct SidebarServerRow: View {
    let rt: ServerRuntime
    let selected: Bool
    @State private var hover = false

    var body: some View {
        HStack(spacing: 11) {
            CoreBlockIcon(core: rt.config.core, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(rt.config.name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(rt.config.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if rt.state == .running, !rt.onlinePlayers.isEmpty {
                Text("\(rt.onlinePlayers.count)")
                    .font(.system(size: 10.5, weight: .bold))
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Theme.green).clipShape(Capsule())
            }
            StatusDot(state: rt.state)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(selected ? Theme.sidebarSelected : (hover ? Theme.sidebarHover : .clear))
        .overlay(alignment: .leading) {
            if selected { Rectangle().fill(.white).frame(width: 3) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .contentShape(Rectangle())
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
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 34, height: 26)
                    .foregroundStyle(Theme.textSecondary)
                Text(title).font(.system(size: 13.5, weight: .medium)).foregroundStyle(selected ? .white : Theme.textSecondary)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(selected ? Theme.sidebarSelected : (hover ? Theme.sidebarHover : .clear))
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Пустой экран

struct WelcomeView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ZStack(alignment: .bottom) {
            PixelBanner(seed: 42, biome: .plains)
            VStack(spacing: 18) {
                Text(tr("Свой сервер Minecraft за пару кликов", "Your own Minecraft server in a few clicks"))
                    .font(.system(size: 30, weight: .heavy))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 0, x: 0, y: 2)
                Text(tr("Выберите ядро и версию — BlockHost сам скачает Java, сервер и всё настроит.",
                        "Pick a core and version — BlockHost downloads Java and the server and sets everything up."))
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.85))
                Button(tr("Создать сервер", "Create server")) { store.route = .create }
                    .buttonStyle(PlayButtonStyle())
                    .padding(.top, 6)
            }
            .padding(.bottom, 70)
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
