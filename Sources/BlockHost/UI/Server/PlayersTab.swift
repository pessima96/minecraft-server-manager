import SwiftUI

struct PlayersTab: View {
    let rt: ServerRuntime
    enum Section: Hashable { case online, list(PlayerListKind) }
    @State private var section: Section = .online
    @State private var entries: [PlayerEntry] = []
    @State private var input = ""
    @State private var busy = false
    @State private var error: String?

    private var onlineMode: Bool { (rt.properties["online-mode"] ?? "true") == "true" }
    private var whitelistOn: Bool { (rt.properties["white-list"] ?? "false") == "true" }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                SectionLabel(text: tr("Списки", "Lists")).padding(.horizontal, 12).padding(.bottom, 6)
                navRow(.online, icon: "person.wave.2.fill", title: tr("Онлайн", "Online"), count: rt.onlinePlayers.count)
                ForEach(PlayerListKind.allCases) { k in
                    navRow(.list(k), icon: icon(k), title: k.title, count: nil)
                }
                Spacer()
            }
            .padding(.vertical, 20)
            .padding(.horizontal, 10)
            .frame(width: 210)
            .background(Theme.sidebar.opacity(0.5))
            .overlay(alignment: .trailing) { Rectangle().fill(Theme.hairline).frame(width: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let error { Banner(kind: .error, text: error) }
                    switch section {
                    case .online: onlineView
                    case .list(let k): listView(k)
                    }
                }
                .padding(28)
                .frame(maxWidth: 820, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
        }
        .onChange(of: section) { _, _ in reload() }
        .onAppear(perform: reload)
    }

    private func icon(_ k: PlayerListKind) -> String {
        switch k {
        case .whitelist: return "checklist"
        case .ops: return "crown.fill"
        case .bans: return "hand.raised.fill"
        case .ipBans: return "network.slash"
        }
    }

    private func navRow(_ s: Section, icon: String, title: String, count: Int?) -> some View {
        Button { section = s; error = nil } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 18).foregroundStyle(section == s ? Theme.accentText : Theme.textSecondary)
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(section == s ? Theme.text : Theme.textSecondary)
                Spacer()
                if let count { Text("\(count)").font(.mono(11)).foregroundStyle(Theme.textMuted) }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(section == s ? Theme.sidebarSelected : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Онлайн

    private var onlineView: some View {
        Card(title: tr("Игроки на сервере", "Players on the server"),
             subtitle: rt.state == .running ? "\(rt.onlinePlayers.count) / \(rt.maxPlayers)" : tr("Сервер не запущен", "Server is not running")) {
            if rt.onlinePlayers.isEmpty {
                Text(tr("Сейчас никого нет.", "Nobody is online.")).font(.system(size: 13)).foregroundStyle(Theme.textMuted)
            }
            VStack(spacing: 4) {
                ForEach(rt.onlinePlayers, id: \.self) { name in
                    HStack(spacing: 12) {
                        PlayerHead(name: name, size: 28)
                        Text(name).font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Menu {
                            Button(tr("Сделать оператором", "Make operator")) { rt.send("op \(name)") }
                            Button(tr("Снять оператора", "Remove operator")) { rt.send("deop \(name)") }
                            Divider()
                            Button(tr("Творческий режим", "Creative mode")) { rt.send("gamemode creative \(name)") }
                            Button(tr("Выживание", "Survival mode")) { rt.send("gamemode survival \(name)") }
                            Button(tr("Наблюдатель", "Spectator mode")) { rt.send("gamemode spectator \(name)") }
                            Divider()
                            Button(tr("В белый список", "Add to whitelist")) { rt.send("whitelist add \(name)") }
                        } label: {
                            Text(tr("Действия", "Actions"))
                        }
                        .menuStyle(.borderlessButton)
                        .frame(width: 100)
                        Button(tr("Кикнуть", "Kick")) { rt.send("kick \(name)") }.buttonStyle(.mc(.secondary, compact: true))
                        Button(tr("Забанить", "Ban")) { rt.send("ban \(name)") }.buttonStyle(.mc(.danger, compact: true))
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }

    // MARK: Списки

    private func listView(_ k: PlayerListKind) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if k == .whitelist {
                Card {
                    SettingRow(title: tr("Белый список включён", "Whitelist enabled"),
                               help: tr("Когда включено, на сервер могут зайти только игроки из списка ниже.", "When enabled, only players below can join.")) {
                        Toggle("", isOn: Binding(get: { whitelistOn }, set: setWhitelist)).toggleStyle(.switch).tint(Theme.accent).labelsHidden()
                    }
                }
            }
            if k != .ipBans && !onlineMode {
                Banner(kind: .info, text: tr("Сервер в режиме без лицензии: UUID игроков вычисляются по нику.", "Server is in offline mode: player UUIDs are derived from names."))
            }
            Card(title: k.title, subtitle: "\(entries.count)") {
                HStack {
                    TextField(k == .ipBans ? tr("IP-адрес", "IP address") : tr("Ник игрока", "Player name"), text: $input)
                        .textFieldStyle(.mc)
                        .onSubmit { add(k) }
                    Button(tr("Добавить", "Add")) { add(k) }
                        .buttonStyle(.mcPrimary)
                        .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                    if busy { ProgressView().controlSize(.small) }
                }
                VStack(spacing: 2) {
                    ForEach(entries) { e in
                        HStack(spacing: 12) {
                            if e.ip == nil { PlayerHead(name: e.name, size: 24) } else { Image(systemName: "network").frame(width: 24) }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(e.display).font(.system(size: 13, weight: .semibold))
                                if let u = e.uuid { Text(u).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Theme.textMuted) }
                            }
                            Spacer()
                            if let lvl = e.level { Chip(text: tr("уровень \(lvl)", "level \(lvl)")) }
                            Button { remove(k, e) } label: { Image(systemName: "xmark") }
                                .buttonStyle(.mc(.ghost, compact: true))
                                .help(tr("Убрать", "Remove"))
                        }
                        .padding(.vertical, 5)
                    }
                    if entries.isEmpty {
                        Text(tr("Список пуст.", "The list is empty.")).font(.system(size: 13)).foregroundStyle(Theme.textMuted).padding(.vertical, 6)
                    }
                }
            }
        }
    }

    private func reload() {
        if case .list(let k) = section { entries = PlayerLists.load(k, dir: rt.dir) }
    }

    private func reloadSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { reload() }
    }

    private func setWhitelist(_ on: Bool) {
        var p = rt.properties
        p["white-list"] = on ? "true" : "false"
        try? rt.saveProperties(p)
        if rt.state == .running { rt.send(on ? "whitelist on" : "whitelist off") }
    }

    private func add(_ k: PlayerListKind) {
        let v = input.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty else { return }
        error = nil
        if rt.state == .running {
            rt.send(k.addCommand(v))
            input = ""
            reloadSoon()
            return
        }
        busy = true
        Task {
            do {
                try await PlayerLists.add(k, value: v, dir: rt.dir, onlineMode: onlineMode)
                input = ""
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
            reload()
        }
    }

    private func remove(_ k: PlayerListKind, _ e: PlayerEntry) {
        if rt.state == .running {
            rt.send(k.removeCommand(e.ip ?? e.name))
            reloadSoon()
        } else {
            do { try PlayerLists.remove(k, entry: e, dir: rt.dir) } catch { self.error = error.localizedDescription }
            reload()
        }
    }
}
