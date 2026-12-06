import SwiftUI

struct OverviewTab: View {
    let rt: ServerRuntime
    let openTab: (ServerTab) -> Void
    @State private var localIP = NetworkInfo.localIPv4()
    @State private var copied = false

    private var address: String { "\(localIP ?? "localhost"):\(rt.port)" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let hint = rt.hint { Banner(kind: .warning, text: hint).frame(maxWidth: 760) }
                if case .crashed(let code) = rt.state {
                    Banner(kind: .error, text: tr("Сервер завершился с ошибкой (код \(code)). Подробности — во вкладке «Консоль».",
                                                  "Server exited with error (code \(code)). See the Console tab."))
                        .frame(maxWidth: 760)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 28) {
                        hero.frame(maxWidth: .infinity, alignment: .leading)
                        monitor.frame(width: 330)
                    }
                    VStack(alignment: .leading, spacing: 22) {
                        hero
                        monitor.frame(maxWidth: 460)
                    }
                }
                rows
            }
            .padding(.horizontal, 28)
            .padding(.top, 26)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.automatic)
    }

    // Крупный заголовок: белая строка + зелёная строка с адресом.
    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(headline)
                .font(.display(40)).tracking(-1.2)
                .foregroundStyle(Theme.text)
                .shadow(color: .black.opacity(0.35), radius: 12)
            Text(address)
                .font(.system(size: 40, weight: .bold, design: .rounded)).tracking(-1)
                .foregroundStyle(LinearGradient(colors: [Theme.accentText, Theme.accent], startPoint: .leading, endPoint: .trailing))
                .shadow(color: Theme.accentDeep.opacity(0.4), radius: 16)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .textSelection(.enabled)
                .padding(.bottom, 14)
            Text(description)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(3)
                .frame(maxWidth: 520, alignment: .leading)
                .shadow(color: .black.opacity(0.5), radius: 6)
                .padding(.bottom, 18)
            HStack(spacing: 10) {
                Button {
                    copyToPasteboard(address)
                    copied = true
                    Task { try? await Task.sleep(nanoseconds: 1_500_000_000); copied = false }
                } label: {
                    Label(copied ? tr("Скопировано", "Copied") : tr("Копировать адрес", "Copy address"),
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.mcPrimary)
                Button { openTab(.network) } label: { Label(tr("Позвать друзей", "Invite friends"), systemImage: "person.2") }
                    .buttonStyle(.mc(.secondary))
            }
        }
    }

    private var headline: String {
        switch rt.state {
        case .running: return tr("Сервер работает.", "Server is up.")
        case .starting: return tr("Запускаемся…", "Starting up…")
        case .stopping: return tr("Останавливаемся…", "Stopping…")
        case .crashed: return tr("Сервер упал.", "Server crashed.")
        default: return rt.config.installed ? tr("Готов к запуску.", "Ready to start.") : tr("Не установлен.", "Not installed.")
        }
    }

    private var description: String {
        let motd = rt.properties["motd"].flatMap { $0.isEmpty ? nil : $0 }
        var parts = ["\(rt.config.core.displayName) \(rt.config.mcVersion)", "Java \(rt.config.javaMajor)",
                     tr("до \(formatMB(rt.config.maxMemoryMB)) памяти", "up to \(formatMB(rt.config.maxMemoryMB)) RAM")]
        if let l = rt.config.loaderVersion {
            parts.insert(rt.config.core == .paper ? "build \(l)" : l.replacingOccurrences(of: rt.config.mcVersion + "-", with: ""), at: 1)
        }
        let line = parts.joined(separator: " · ") + "."
        if let motd { return line + " " + tr("Описание: «\(motd)».", "MOTD: “\(motd)”.") }
        return line + " " + tr("Друзья в той же сети заходят по этому адресу.", "Friends on the same network join with this address.")
    }

    // Карточка как «Benchmarks» у Horizon.
    private var monitor: some View {
        let active = rt.state.isActive
        return VStack(alignment: .leading, spacing: 18) {
            HStack {
                SectionLabel(text: tr("Мониторинг", "Monitoring"))
                Spacer()
                if active {
                    Sparkline(values: rt.cpuHistory, maxValue: 100, color: Theme.accent).frame(width: 70, height: 16)
                }
            }
            (Text("\(rt.onlinePlayers.count)").foregroundColor(Theme.accentText) +
             Text(tr(" из \(rt.maxPlayers) игроков", " of \(rt.maxPlayers) players")).foregroundColor(Theme.text))
                .font(.system(size: 24, weight: .bold)).tracking(-0.5)
            Text(active ? tr("Нагрузка на этот Mac прямо сейчас.", "Load on this Mac right now.")
                        : tr("Запустите сервер, чтобы увидеть нагрузку.", "Start the server to see its load."))
                .font(.system(size: 12.5)).foregroundStyle(Theme.textMuted)
            MeterRow(icon: "cpu", title: tr("Процессор", "CPU"), value: active ? String(format: "%.0f", rt.cpuNow) : "—", unit: active ? "%" : "",
                     fraction: active ? rt.cpuNow / 100 : nil, dim: !active)
            MeterRow(icon: "memorychip", title: tr("Память", "Memory"), value: active ? formatMB(Int(rt.memNowMB)) : "—",
                     unit: active ? "/ " + formatMB(rt.config.maxMemoryMB) : "",
                     fraction: active ? rt.memNowMB / Double(max(1, rt.config.maxMemoryMB)) : nil, color: Theme.cyan, dim: !active)
            MeterRow(icon: "person.2", title: tr("Игроки", "Players"), value: "\(rt.onlinePlayers.count)", unit: "/ \(rt.maxPlayers)",
                     fraction: Double(rt.onlinePlayers.count) / Double(max(1, rt.maxPlayers)), color: Theme.accentText, dim: !active)
        }
        .padding(20)
        .glass()
    }

    // Нумерованный список как на главной лаунчера Horizon.
    private var rows: some View {
        VStack(spacing: 0) {
            NumberedRow(number: 1, title: tr("Игроки онлайн", "Players online"),
                        subtitle: rt.onlinePlayers.isEmpty ? tr("Пока никого нет.", "Nobody here yet.") : rt.onlinePlayers.prefix(8).joined(separator: ", "),
                        divider: false) {
                HStack(spacing: -6) {
                    ForEach(rt.onlinePlayers.prefix(5), id: \.self) { n in
                        PlayerHead(name: n, size: 22).overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Theme.panel, lineWidth: 1.5))
                    }
                }
                Button(tr("Игроки…", "Players…")) { openTab(.players) }.buttonStyle(.mc(.ghost, compact: true))
            }
            NumberedRow(number: 2, title: tr("Консоль", "Console"), subtitle: lastConsoleLine) {
                Button(tr("Открыть…", "Open…")) { openTab(.console) }.buttonStyle(.mc(.ghost, compact: true))
            }
            if let kind = rt.config.core.contentKind {
                NumberedRow(number: 3, title: kind.title,
                            subtitle: tr("Каталог Modrinth: установка в один клик вместе с зависимостями.", "Modrinth catalog: one-click install with dependencies.")) {
                    Button(tr("Каталог…", "Browse…")) { openTab(.content) }.buttonStyle(.mc(.ghost, compact: true))
                }
            }
            NumberedRow(number: rt.config.core.contentKind == nil ? 3 : 4, title: tr("Мир и бэкапы", "World & backups"),
                        subtitle: rt.config.backupEnabled ? tr("Автобэкап каждые \(rt.config.backupIntervalHours) ч, хранится \(rt.config.backupKeep).",
                                                               "Auto-backup every \(rt.config.backupIntervalHours) h, keeping \(rt.config.backupKeep).")
                                                         : tr("Автоматические бэкапы выключены.", "Automatic backups are off.")) {
                Button(tr("Миры…", "Worlds…")) { openTab(.worlds) }.buttonStyle(.mc(.ghost, compact: true))
            }
            NumberedRow(number: rt.config.core.contentKind == nil ? 4 : 5, title: tr("Настройки сервера", "Server settings"),
                        subtitle: tr("Режим игры, сложность, память, Java — всё без блокнота.", "Game mode, difficulty, memory, Java — no text editor needed.")) {
                Button(tr("Настроить…", "Configure…")) { openTab(.settings) }.buttonStyle(.mc(.ghost, compact: true))
            }
        }
        .padding(.horizontal, 4)
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1) }
        .shadow(color: .black.opacity(0.6), radius: 8)
        .padding(.top, 8)
    }

    private var lastConsoleLine: String {
        let _ = rt.consoleRevision
        return rt.console.lines.last?.text ?? tr("Консоль пуста. Запустите сервер.", "Console is empty. Start the server.")
    }
}

struct Chip: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.mono(10.5))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Rectangle().fill(Color.white.opacity(0.08)))
    }
}

/// Пиксельная «голова» игрока, сгенерированная из ника (без внешних сервисов).
struct PlayerHead: View {
    let name: String
    var size: CGFloat = 24

    var body: some View {
        Canvas { ctx, s in
            var rng = SplitMix64(UInt64(bitPattern: Int64(name.utf8.reduce(5381) { ($0 &* 33) &+ Int($1) })))
            let hue = rng.double()
            let skin = Color(hue: 0.07, saturation: 0.35 + rng.double() * 0.2, brightness: 0.55 + rng.double() * 0.35)
            let hair = Color(hue: hue, saturation: 0.5, brightness: 0.25 + rng.double() * 0.3)
            let eye = Color(hue: rng.double(), saturation: 0.6, brightness: 0.7)
            let p = s.width / 8
            for y in 0..<8 {
                for x in 0..<8 {
                    var c = skin
                    if y < 2 || (y == 2 && (x == 0 || x == 7)) { c = hair }
                    if y == 4 && (x == 1 || x == 5) { c = .white }
                    if y == 4 && (x == 2 || x == 6) { c = eye }
                    if y == 6 && (3...4).contains(x) { c = Color(hue: 0.05, saturation: 0.5, brightness: 0.35) }
                    ctx.fill(Path(CGRect(x: CGFloat(x) * p, y: CGFloat(y) * p, width: p + 0.3, height: p + 0.3)), with: .color(c))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 2))
    }
}
