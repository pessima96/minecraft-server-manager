import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Описание известного параметра server.properties для удобного редактирования.
struct PropDef: Identifiable {
    enum Kind {
        case bool
        case int(ClosedRange<Int>)
        case choice([(String, String)])
        case text
        case secret
    }
    enum Group { case general, world, network }

    let key: String
    let title: String
    let help: String?
    let kind: Kind
    let group: Group
    var onlyIfPresent = false
    var id: String { key }

    static func all(mcVersion: String) -> [PropDef] {
        let modernLevelTypes = VersionService.compareNumeric(mcVersion.hasPrefix("1.") ? mcVersion : "1.99", "1.19") >= 0
        let levelTypes: [(String, String)] = modernLevelTypes
            ? [("minecraft:normal", tr("Обычный", "Default")), ("minecraft:flat", tr("Плоский", "Flat")),
               ("minecraft:large_biomes", tr("Большие биомы", "Large biomes")), ("minecraft:amplified", tr("Расширенный", "Amplified")),
               ("minecraft:single_biome_surface", tr("Один биом", "Single biome"))]
            : [("default", tr("Обычный", "Default")), ("flat", tr("Плоский", "Flat")),
               ("largeBiomes", tr("Большие биомы", "Large biomes")), ("amplified", tr("Расширенный", "Amplified"))]
        return [
            PropDef(key: "motd", title: tr("Описание сервера (MOTD)", "Server description (MOTD)"), help: tr("Текст в списке серверов", "Shown in the server list"), kind: .text, group: .general),
            PropDef(key: "max-players", title: tr("Максимум игроков", "Max players"), help: nil, kind: .int(1...1000), group: .general),
            PropDef(key: "gamemode", title: tr("Режим игры", "Game mode"), help: nil, kind: .choice([
                ("survival", tr("Выживание", "Survival")), ("creative", tr("Творческий", "Creative")),
                ("adventure", tr("Приключение", "Adventure")), ("spectator", tr("Наблюдатель", "Spectator"))]), group: .general),
            PropDef(key: "difficulty", title: tr("Сложность", "Difficulty"), help: nil, kind: .choice([
                ("peaceful", tr("Мирная", "Peaceful")), ("easy", tr("Лёгкая", "Easy")),
                ("normal", tr("Нормальная", "Normal")), ("hard", tr("Сложная", "Hard"))]), group: .general),
            PropDef(key: "hardcore", title: tr("Хардкор", "Hardcore"), help: tr("Одна жизнь, после смерти — режим наблюдателя", "One life; spectator after death"), kind: .bool, group: .general),
            PropDef(key: "pvp", title: "PvP", help: tr("Игроки могут наносить урон друг другу", "Players can damage each other"), kind: .bool, group: .general, onlyIfPresent: true),
            PropDef(key: "online-mode", title: tr("Только лицензия", "Online mode (licensed only)"), help: tr("Выключите, чтобы пускать игроков с пиратскими лаунчерами (небезопасно)", "Turn off to allow non-premium launchers (unsafe)"), kind: .bool, group: .general),
            PropDef(key: "white-list", title: tr("Белый список", "Whitelist"), help: tr("Заходить могут только игроки из списка", "Only listed players can join"), kind: .bool, group: .general),
            PropDef(key: "enforce-whitelist", title: tr("Кикать не из белого списка", "Enforce whitelist"), help: tr("При перезагрузке списка выгонять тех, кого в нём нет", "Kick non-whitelisted players on reload"), kind: .bool, group: .general),
            PropDef(key: "allow-flight", title: tr("Разрешить полёт", "Allow flight"), help: tr("Не кикать за полёт (нужно для некоторых модов)", "Don't kick for flying (needed by some mods)"), kind: .bool, group: .general),
            PropDef(key: "force-gamemode", title: tr("Принудительный режим игры", "Force game mode"), help: nil, kind: .bool, group: .general),
            PropDef(key: "spawn-protection", title: tr("Защита спавна (блоков)", "Spawn protection (blocks)"), help: tr("0 — отключить", "0 to disable"), kind: .int(0...256), group: .general),
            PropDef(key: "player-idle-timeout", title: tr("Кик за AFK (минут)", "AFK kick (minutes)"), help: tr("0 — не кикать", "0 to disable"), kind: .int(0...1440), group: .general),

            PropDef(key: "level-name", title: tr("Имя папки мира", "World folder name"), help: tr("Новое имя = новый мир", "New name = new world"), kind: .text, group: .world),
            PropDef(key: "level-seed", title: tr("Сид мира", "World seed"), help: tr("Применяется при создании нового мира", "Used when a new world is generated"), kind: .text, group: .world),
            PropDef(key: "level-type", title: tr("Тип мира", "World type"), help: tr("Применяется при создании нового мира", "Used when a new world is generated"), kind: .choice(levelTypes), group: .world),
            PropDef(key: "generate-structures", title: tr("Генерировать постройки", "Generate structures"), help: tr("Деревни, храмы, крепости", "Villages, temples, strongholds"), kind: .bool, group: .world),
            PropDef(key: "allow-nether", title: tr("Разрешить Незер", "Allow Nether"), help: nil, kind: .bool, group: .world),
            PropDef(key: "spawn-monsters", title: tr("Монстры", "Spawn monsters"), help: nil, kind: .bool, group: .world, onlyIfPresent: true),
            PropDef(key: "spawn-animals", title: tr("Животные", "Spawn animals"), help: nil, kind: .bool, group: .world, onlyIfPresent: true),
            PropDef(key: "spawn-npcs", title: tr("Жители", "Spawn villagers"), help: nil, kind: .bool, group: .world, onlyIfPresent: true),
            PropDef(key: "view-distance", title: tr("Дальность прорисовки (чанков)", "View distance (chunks)"), help: tr("Меньше — легче для сервера", "Lower is lighter on the server"), kind: .int(2...32), group: .world),
            PropDef(key: "simulation-distance", title: tr("Дальность симуляции (чанков)", "Simulation distance (chunks)"), help: tr("Где работают мобы и механизмы", "Where mobs and redstone tick"), kind: .int(2...32), group: .world),

            PropDef(key: "server-port", title: tr("Порт", "Port"), help: tr("По умолчанию 25565", "Default 25565"), kind: .int(1024...65535), group: .network),
            PropDef(key: "server-ip", title: tr("IP для привязки", "Bind IP"), help: tr("Оставьте пустым", "Leave empty"), kind: .text, group: .network),
            PropDef(key: "enable-status", title: tr("Показывать в списке серверов", "Show in server list"), help: nil, kind: .bool, group: .network),
            PropDef(key: "enable-query", title: "Query", help: tr("Для сайтов мониторинга", "For server monitoring sites"), kind: .bool, group: .network),
            PropDef(key: "enable-rcon", title: "RCON", help: tr("Удалённое управление консолью", "Remote console access"), kind: .bool, group: .network),
            PropDef(key: "rcon.port", title: tr("Порт RCON", "RCON port"), help: nil, kind: .int(1024...65535), group: .network),
            PropDef(key: "rcon.password", title: tr("Пароль RCON", "RCON password"), help: nil, kind: .secret, group: .network),
            PropDef(key: "network-compression-threshold", title: tr("Порог сжатия трафика", "Compression threshold"), help: tr("-1 — без сжатия", "-1 disables compression"), kind: .int(-1...65535), group: .network),
        ]
    }
}

struct ServerSettingsTab: View {
    @Environment(AppStore.self) private var store
    let rt: ServerRuntime

    @State private var props: [String: String] = [:]
    @State private var originalProps: [String: String] = [:]
    @State private var cfg: ServerConfig
    @State private var confirmDelete = false
    @State private var showAdvancedProps = false
    @State private var iconVersion = 0
    @State private var error: String?

    init(rt: ServerRuntime) {
        self.rt = rt
        _cfg = State(initialValue: rt.config)
    }

    private var defs: [PropDef] { PropDef.all(mcVersion: rt.config.mcVersion) }
    private var dirty: Bool { props != originalProps || cfg != rt.config }
    private var physicalMB: Int { ProcessStats.physicalMemoryMB }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if rt.state.isActive {
                        Banner(kind: .info, text: tr("Изменения вступят в силу после перезапуска сервера.", "Changes take effect after restarting the server."))
                    }
                    if let error { Banner(kind: .error, text: error) }
                    if originalProps.isEmpty {
                        Banner(kind: .info, text: tr("Полный список параметров появится после первого запуска сервера.", "The full list of options appears after the first server start."))
                    }
                    generalCard
                    propsCard(tr("Игра", "Gameplay"), group: .general)
                    propsCard(tr("Мир", "World"), group: .world)
                    performanceCard
                    propsCard(tr("Сеть", "Network"), group: .network)
                    advancedCard
                    dangerCard
                }
                .padding(28)
                .frame(maxWidth: 900, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            if dirty { saveBar }
        }
        .onAppear(perform: load)
    }

    private func load() {
        rt.reloadProperties()
        let d = rt.properties.dictionary
        props = d
        originalProps = d
        cfg = rt.config
    }

    private func save() {
        var file = rt.properties
        for (k, v) in props where originalProps[k] != v { file[k] = v }
        if let port = props["server-port"], props["query.port"] != nil, originalProps["server-port"] != port { file["query.port"] = port }
        do {
            try rt.saveProperties(file)
            rt.config = cfg
            rt.saveConfig()
            rt.scheduleBackups()
            load()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private var saveBar: some View {
        HStack {
            Image(systemName: "pencil.circle.fill").foregroundStyle(Theme.yellow)
            Text(tr("Есть несохранённые изменения", "You have unsaved changes")).font(.system(size: 13, weight: .medium))
            Spacer()
            Button(tr("Отменить", "Discard"), action: load).buttonStyle(.mc)
            Button(tr("Сохранить", "Save"), action: save).buttonStyle(.mcPrimary).keyboardShortcut("s")
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 12)
        .background(Theme.panelLight)
    }

    // MARK: Карточки

    private var generalCard: some View {
        Card(title: tr("Сервер", "Server")) {
            HStack(alignment: .top, spacing: 18) {
                VStack(spacing: 8) {
                    ServerIconView(dir: rt.dir, core: rt.config.core, version: iconVersion)
                        .frame(width: 64, height: 64)
                    Button(tr("Иконка…", "Icon…"), action: pickIcon).buttonStyle(.mc(.secondary, compact: true)).fixedSize()
                }
                VStack(alignment: .leading, spacing: 10) {
                    SettingRow(title: tr("Название в BlockHost", "Name in BlockHost")) {
                        TextField("", text: $cfg.name).textFieldStyle(.mc).frame(width: 280)
                    }
                    SettingRow(title: tr("Обложка", "Banner")) {
                        Picker("", selection: Binding(get: { cfg.biome ?? cfg.core.defaultBiome }, set: { cfg.biome = $0 })) {
                            ForEach(BannerBiome.allCases) { Text($0.title).tag($0) }
                        }
                        .labelsHidden().frame(width: 200)
                    }
                    SettingRow(title: tr("Автоперезапуск при падении", "Auto-restart on crash")) {
                        Toggle("", isOn: $cfg.autoRestart).toggleStyle(.switch).tint(Theme.accent).labelsHidden()
                    }
                    SettingRow(title: tr("Открывать порт (UPnP) при запуске", "Open port (UPnP) on start"), help: tr("Чтобы друзья могли подключиться из интернета", "So friends can connect over the internet")) {
                        Toggle("", isOn: $cfg.upnpOnStart).toggleStyle(.switch).tint(Theme.accent).labelsHidden()
                    }
                }
            }
        }
    }

    private func propsCard(_ title: String, group: PropDef.Group) -> some View {
        let list = defs.filter { $0.group == group && (!$0.onlyIfPresent || originalProps[$0.key] != nil) }
        return Card(title: title) {
            VStack(spacing: 6) {
                ForEach(list) { d in
                    SettingRow(title: d.title, help: d.help) { editor(for: d) }
                    if d.id != list.last?.id { Divider().overlay(Color.white.opacity(0.04)) }
                }
            }
        }
    }

    @ViewBuilder
    private func editor(for d: PropDef) -> some View {
        switch d.kind {
        case .bool:
            Toggle("", isOn: Binding(get: { (props[d.key] ?? defaultValue(d)) == "true" }, set: { props[d.key] = $0 ? "true" : "false" }))
                .toggleStyle(.switch).tint(Theme.accent).labelsHidden()
        case .int(let range):
            HStack(spacing: 6) {
                TextField("", value: Binding(get: { Int(props[d.key] ?? defaultValue(d)) ?? range.lowerBound },
                                             set: { props[d.key] = String(min(range.upperBound, max(range.lowerBound, $0))) }),
                          format: .number.grouping(.never))
                    .textFieldStyle(.mc).frame(width: 90).multilineTextAlignment(.trailing)
                Stepper("", value: Binding(get: { Int(props[d.key] ?? defaultValue(d)) ?? range.lowerBound },
                                           set: { props[d.key] = String($0) }), in: range)
                    .labelsHidden()
            }
        case .choice(let options):
            Picker("", selection: Binding(get: { props[d.key] ?? defaultValue(d) }, set: { props[d.key] = $0 })) {
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
                let cur = props[d.key] ?? defaultValue(d)
                if !options.contains(where: { $0.0 == cur }) { Text(cur).tag(cur) }
            }
            .labelsHidden().frame(width: 200)
        case .text:
            TextField("", text: Binding(get: { props[d.key] ?? "" }, set: { props[d.key] = $0 }))
                .textFieldStyle(.mc).frame(width: 280)
        case .secret:
            SecureField("", text: Binding(get: { props[d.key] ?? "" }, set: { props[d.key] = $0 }))
                .textFieldStyle(.mc).frame(width: 280)
        }
    }

    private func defaultValue(_ d: PropDef) -> String {
        let defaults: [String: String] = [
            "max-players": "20", "gamemode": "survival", "difficulty": "easy", "hardcore": "false", "pvp": "true",
            "online-mode": "true", "white-list": "false", "enforce-whitelist": "false", "allow-flight": "false",
            "force-gamemode": "false", "spawn-protection": "16", "player-idle-timeout": "0", "level-name": "world",
            "level-type": "minecraft:normal", "generate-structures": "true", "allow-nether": "true", "view-distance": "10",
            "simulation-distance": "10", "server-port": "25565", "enable-status": "true", "enable-query": "false",
            "enable-rcon": "false", "rcon.port": "25575", "network-compression-threshold": "256",
            "spawn-monsters": "true", "spawn-animals": "true", "spawn-npcs": "true",
        ]
        return defaults[d.key] ?? ""
    }

    private var performanceCard: some View {
        let maxRAM = max(1024, min(65536, physicalMB - 1024))
        return Card(title: tr("Производительность и Java", "Performance & Java"),
                    subtitle: tr("В этом Mac \(formatMB(physicalMB)) памяти. Оставьте системе хотя бы 3–4 GB.",
                                 "This Mac has \(formatMB(physicalMB)) of memory. Leave at least 3–4 GB for macOS.")) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(tr("Выделено памяти", "Allocated memory")).font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text(formatMB(cfg.maxMemoryMB)).font(.system(size: 15, weight: .heavy).monospacedDigit())
                }
                Slider(value: Binding(get: { Double(cfg.maxMemoryMB) }, set: { cfg.maxMemoryMB = Int($0 / 256) * 256 }),
                       in: 512...Double(maxRAM), step: 256)
                    .tint(Theme.accent)
                Text(memoryAdvice).font(.system(size: 11.5)).foregroundStyle(Theme.textMuted)
                Divider().overlay(Color.white.opacity(0.04))
                SettingRow(title: tr("Стартовая память (Xms)", "Initial memory (Xms)"), help: tr("Меньше — экономнее, пока сервер не нагружен", "Lower saves RAM while the server is idle")) {
                    Picker("", selection: $cfg.minMemoryMB) {
                        ForEach([256, 512, 1024, 2048, 4096].filter { $0 <= cfg.maxMemoryMB }, id: \.self) { Text(formatMB($0)).tag($0) }
                        if ![256, 512, 1024, 2048, 4096].contains(cfg.minMemoryMB) { Text(formatMB(cfg.minMemoryMB)).tag(cfg.minMemoryMB) }
                    }.labelsHidden().frame(width: 120)
                }
                SettingRow(title: tr("Оптимизированные флаги JVM", "Optimized JVM flags"), help: tr("Настройки сборщика мусора от сообщества Paper (флаги Aikar)", "Garbage collector tuning from the Paper community (Aikar's flags)")) {
                    Toggle("", isOn: $cfg.optimizedFlags).toggleStyle(.switch).tint(Theme.accent).labelsHidden()
                }
                SettingRow(title: tr("Версия Java", "Java version"), help: tr("Подбирается автоматически под версию Minecraft", "Picked automatically for the Minecraft version")) {
                    Picker("", selection: $cfg.javaMajor) {
                        ForEach(JavaManager.supportedMajors, id: \.self) { Text("Java \($0)").tag($0) }
                    }.labelsHidden().frame(width: 120)
                }
                SettingRow(title: tr("Дополнительные аргументы JVM", "Extra JVM arguments"), help: tr("Для опытных: например -Dlog4j2.formatMsgNoLookups=true", "Advanced: e.g. -Dlog4j2.formatMsgNoLookups=true")) {
                    TextField("", text: $cfg.extraJVMArgs).textFieldStyle(.mc).frame(width: 280)
                }
            }
        }
    }

    private var memoryAdvice: String {
        switch rt.config.core {
        case .vanilla, .paper, .purpur:
            return tr("Для 1–10 игроков обычно хватает 2–4 GB.", "2–4 GB is usually enough for 1–10 players.")
        case .fabric:
            return tr("Для Fabric с десятком модов — 3–4 GB, для больших сборок — 6 GB+.", "Fabric with a dozen mods: 3–4 GB; big packs: 6 GB+.")
        case .forge, .neoforge:
            return tr("Для модпаков на Forge/NeoForge обычно нужно 4–8 GB.", "Forge/NeoForge modpacks usually need 4–8 GB.")
        }
    }

    private var advancedCard: some View {
        let known = Set(defs.map(\.key) + ["query.port"])
        let others = props.keys.filter { !known.contains($0) }.sorted()
        return Card(title: tr("Все остальные параметры", "All other options"),
                    subtitle: tr("\(others.count) параметров server.properties", "\(others.count) server.properties options")) {
            DisclosureGroup(isExpanded: $showAdvancedProps) {
                VStack(spacing: 6) {
                    ForEach(others, id: \.self) { key in
                        HStack {
                            Text(key).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                            Spacer()
                            if props[key] == "true" || props[key] == "false" {
                                Toggle("", isOn: Binding(get: { props[key] == "true" }, set: { props[key] = $0 ? "true" : "false" }))
                                    .toggleStyle(.switch).tint(Theme.accent).labelsHidden()
                            } else {
                                TextField("", text: Binding(get: { props[key] ?? "" }, set: { props[key] = $0 }))
                                    .textFieldStyle(.mc).frame(width: 300)
                            }
                        }
                    }
                }
                .padding(.top, 8)
            } label: {
                Text(showAdvancedProps ? tr("Скрыть", "Hide") : tr("Показать", "Show")).font(.system(size: 13, weight: .medium))
            }
        }
    }

    private var dangerCard: some View {
        Card(title: tr("Файлы и удаление", "Files & removal")) {
            HStack {
                Button { store.open(rt.dir) } label: { Label(tr("Открыть папку сервера", "Open server folder"), systemImage: "folder") }
                    .buttonStyle(.mc)
                Spacer()
                Button { confirmDelete = true } label: { Label(tr("Удалить сервер", "Delete server"), systemImage: "trash") }
                    .buttonStyle(.mcDanger)
            }
        }
        .confirmationDialog(tr("Удалить сервер «\(rt.config.name)»?", "Delete server \"\(rt.config.name)\"?"), isPresented: $confirmDelete) {
            Button(tr("Переместить в Корзину", "Move to Trash"), role: .destructive) { store.deleteServer(rt) }
        } message: {
            Text(tr("Папка сервера со всеми мирами будет перемещена в Корзину.", "The server folder with all worlds will be moved to the Trash."))
        }
    }

    private func pickIcon() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let img = NSImage(contentsOf: url) else { return }
        let size = NSSize(width: 64, height: 64)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        // Обрезаем до квадрата по центру
        let s = min(img.size.width, img.size.height)
        let src = NSRect(x: (img.size.width - s) / 2, y: (img.size.height - s) / 2, width: s, height: s)
        img.draw(in: NSRect(origin: .zero, size: size), from: src, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: rt.dir.appendingPathComponent("server-icon.png"))
            iconVersion += 1
        }
    }
}

struct ServerIconView: View {
    let dir: URL
    let core: ServerCore
    var version = 0

    var body: some View {
        let url = dir.appendingPathComponent("server-icon.png")
        if let img = NSImage(contentsOf: url) {
            Image(nsImage: img).resizable().interpolation(.none).clipShape(RoundedRectangle(cornerRadius: Theme.radius)).id(version)
        } else {
            GeometryReader { g in
                CoreBlockIcon(core: core, size: min(g.size.width, g.size.height))
                    .frame(width: g.size.width, height: g.size.height)
            }
        }
    }
}
