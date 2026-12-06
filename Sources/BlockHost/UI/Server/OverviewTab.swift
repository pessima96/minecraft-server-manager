import SwiftUI

struct OverviewTab: View {
    let rt: ServerRuntime
    let openTab: (ServerTab) -> Void
    @State private var localIP = NetworkInfo.localIPv4()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                hero
                VStack(alignment: .leading, spacing: 18) {
                    if let hint = rt.hint { Banner(kind: .warning, text: hint) }
                    if case .crashed(let code) = rt.state {
                        Banner(kind: .error, text: tr("Сервер завершился с ошибкой (код \(code)). Подробности — во вкладке «Консоль».",
                                                      "Server exited with error (code \(code)). See the Console tab."))
                    }
                    stats
                    HStack(alignment: .top, spacing: 18) {
                        playersCard
                        consolePreview
                    }
                }
                .padding(.horizontal, 28)
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.automatic)
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            PixelBanner(seed: rt.config.bannerSeed, biome: rt.config.bannerBiome)
            HStack(alignment: .bottom, spacing: 16) {
                CoreBlockIcon(core: rt.config.core, size: 64)
                VStack(alignment: .leading, spacing: 6) {
                    Text(rt.properties["motd"].flatMap { $0.isEmpty ? nil : $0 } ?? rt.config.name)
                        .font(.system(size: 22, weight: .heavy))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.7), radius: 0, x: 0, y: 2)
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        Chip(text: rt.config.core.displayName)
                        Chip(text: "Minecraft \(rt.config.mcVersion)")
                        if let l = rt.config.loaderVersion { Chip(text: rt.config.core == .paper ? "build \(l)" : l.replacingOccurrences(of: rt.config.mcVersion + "-", with: "")) }
                        Chip(text: "Java \(rt.config.javaMajor)")
                    }
                }
            }
            .padding(24)
        }
        .frame(height: 230)
        .clipped()
    }

    private var stats: some View {
        HStack(spacing: 14) {
            StatCard(title: "CPU", value: rt.state.isActive ? String(format: "%.0f%%", rt.cpuNow) : "—") {
                Sparkline(values: rt.cpuHistory, maxValue: 100, color: Theme.blue)
            }
            StatCard(title: tr("Память", "Memory"), value: rt.state.isActive ? "\(formatMB(Int(rt.memNowMB)))" : "—",
                     sub: tr("из \(formatMB(rt.config.maxMemoryMB))", "of \(formatMB(rt.config.maxMemoryMB))")) {
                Sparkline(values: rt.memHistory, maxValue: Double(rt.config.maxMemoryMB) * 1.15, color: Theme.greenLight)
            }
            StatCard(title: tr("Игроки", "Players"), value: "\(rt.onlinePlayers.count) / \(rt.maxPlayers)") {
                EmptyView()
            }
            StatCard(title: tr("Адрес в сети", "LAN address"), value: "\(localIP ?? "localhost"):\(rt.port)") {
                HStack {
                    Button(tr("Копировать", "Copy")) { copyToPasteboard("\(localIP ?? "localhost"):\(rt.port)") }
                        .buttonStyle(.mc(.secondary, compact: true))
                    Button(tr("Для друзей", "For friends")) { openTab(.network) }
                        .buttonStyle(.mc(.ghost, compact: true))
                }
            }
        }
        .frame(height: 128)
    }

    private var playersCard: some View {
        Card(title: tr("Онлайн", "Online"), subtitle: rt.onlinePlayers.isEmpty ? tr("Никого нет", "Nobody here") : nil) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(rt.onlinePlayers.prefix(10), id: \.self) { name in
                    HStack(spacing: 10) {
                        PlayerHead(name: name, size: 22)
                        Text(name).font(.system(size: 13, weight: .medium))
                        Spacer()
                    }
                }
                if rt.onlinePlayers.count > 10 {
                    Text(tr("и ещё \(rt.onlinePlayers.count - 10)", "and \(rt.onlinePlayers.count - 10) more")).font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                }
                Button(tr("Управление игроками →", "Manage players →")) { openTab(.players) }
                    .buttonStyle(.mc(.ghost, compact: true))
            }
        }
        .frame(width: 280)
    }

    private var consolePreview: some View {
        Card(title: tr("Последние сообщения", "Recent messages")) {
            let _ = rt.consoleRevision
            VStack(alignment: .leading, spacing: 3) {
                let lines = rt.console.lines.suffix(8)
                if lines.isEmpty {
                    Text(tr("Консоль пуста. Запустите сервер.", "Console is empty. Start the server."))
                        .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                }
                ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                    Text(l.text)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(l.level == .error ? Color(hex: 0xFF6B6B) : (l.level == .warn ? Theme.yellow : Theme.textSecondary))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Button(tr("Открыть консоль →", "Open console →")) { openTab(.console) }
                    .buttonStyle(.mc(.ghost, compact: true))
                    .padding(.top, 4)
            }
        }
    }
}

struct Chip: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.black.opacity(0.45))
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

struct StatCard<Graph: View>: View {
    let title: String
    let value: String
    var sub: String?
    @ViewBuilder var graph: Graph

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: title)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(.system(size: 20, weight: .heavy).monospacedDigit()).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                if let sub { Text(sub).font(.system(size: 11)).foregroundStyle(Theme.textMuted) }
            }
            Spacer(minLength: 0)
            graph.frame(maxWidth: .infinity, maxHeight: 40, alignment: .leading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 4))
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
