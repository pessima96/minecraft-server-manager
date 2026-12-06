import Foundation

// MARK: - Ядро сервера

enum ServerCore: String, Codable, CaseIterable, Identifiable {
    case vanilla, paper, purpur, fabric, forge, neoforge
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .vanilla: return "Vanilla"
        case .paper: return "Paper"
        case .purpur: return "Purpur"
        case .fabric: return "Fabric"
        case .forge: return "Forge"
        case .neoforge: return "NeoForge"
        }
    }

    var summary: String {
        switch self {
        case .vanilla: return tr("Официальный сервер без модификаций", "Official server, no modifications")
        case .paper: return tr("Быстрый сервер с плагинами", "Fast server with plugins")
        case .purpur: return tr("Paper с расширенными настройками", "Paper with extra options")
        case .fabric: return tr("Лёгкие моды, новые версии", "Lightweight mods, latest versions")
        case .forge: return tr("Классические моды и модпаки", "Classic mods and modpacks")
        case .neoforge: return tr("Современный форк Forge", "Modern fork of Forge")
        }
    }

    var contentKind: ContentKind? {
        switch self {
        case .vanilla: return nil
        case .paper, .purpur: return .plugins
        case .fabric, .forge, .neoforge: return .mods
        }
    }

    /// Лоадеры, под которые ищем контент на Modrinth.
    var modrinthLoaders: [String] {
        switch self {
        case .vanilla: return []
        case .paper: return ["paper", "spigot", "bukkit"]
        case .purpur: return ["purpur", "paper", "spigot", "bukkit"]
        case .fabric: return ["fabric"]
        case .forge: return ["forge"]
        case .neoforge: return ["neoforge"]
        }
    }

    var hasLoaderVersion: Bool { self == .fabric || self == .forge || self == .neoforge }

    var defaultBiome: BannerBiome {
        switch self {
        case .vanilla: return .dusk
        case .paper: return .forest
        case .purpur: return .end
        case .fabric: return .snowy
        case .forge: return .desert
        case .neoforge: return .nether
        }
    }
}

enum ContentKind {
    case mods, plugins
    var folder: String { self == .mods ? "mods" : "plugins" }
    var modrinthType: String { self == .mods ? "mod" : "plugin" }
    var title: String { self == .mods ? tr("Моды", "Mods") : tr("Плагины", "Plugins") }
}

enum BannerBiome: String, Codable, CaseIterable, Identifiable {
    case dusk, plains, forest, snowy, desert, nether, end, night
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dusk: return tr("Сумерки", "Dusk")
        case .plains: return tr("Равнины", "Plains")
        case .forest: return tr("Лес на закате", "Sunset forest")
        case .snowy: return tr("Заснеженная тайга", "Snowy taiga")
        case .desert: return tr("Пустыня", "Desert")
        case .nether: return tr("Незер", "Nether")
        case .end: return tr("Энд", "The End")
        case .night: return tr("Ночь", "Night")
        }
    }
}

// MARK: - Конфигурация сервера (хранится в blockhost.json в папке сервера)

struct ServerConfig: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var core: ServerCore
    var mcVersion: String
    var loaderVersion: String?
    var javaMajor: Int = 21
    var maxMemoryMB: Int = 2048
    var minMemoryMB: Int = 512
    var optimizedFlags: Bool = true
    var extraJVMArgs: String = ""
    /// Аргументы запуска после JVM-флагов: ["-jar", "server.jar"] или ["@libraries/.../unix_args.txt"].
    var launchArgs: [String] = ["-jar", "server.jar"]
    var installed: Bool = false
    var autoRestart: Bool = true
    var backupEnabled: Bool = false
    var backupIntervalHours: Int = 6
    var backupKeep: Int = 10
    var backupIncludeAll: Bool = false
    var upnpOnStart: Bool = false
    var biome: BannerBiome?
    var modpackName: String?
    var createdAt: Date = Date()

    init(name: String, core: ServerCore, mcVersion: String, loaderVersion: String? = nil) {
        self.name = name
        self.core = core
        self.mcVersion = mcVersion
        self.loaderVersion = loaderVersion
    }

    var bannerBiome: BannerBiome { biome ?? core.defaultBiome }

    var bannerSeed: UInt64 {
        let u = id.uuid
        return [u.0, u.1, u.2, u.3, u.4, u.5, u.6, u.7].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
    }

    var subtitle: String {
        var s = "\(core.displayName) \(mcVersion)"
        if let m = modpackName { s = "\(m) · " + s }
        return s
    }

    enum CodingKeys: String, CodingKey {
        case id, name, core, mcVersion, loaderVersion, javaMajor, maxMemoryMB, minMemoryMB, optimizedFlags,
             extraJVMArgs, launchArgs, installed, autoRestart, backupEnabled, backupIntervalHours, backupKeep,
             backupIncludeAll, upnpOnStart, biome, modpackName, createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        core = try c.decode(ServerCore.self, forKey: .core)
        mcVersion = try c.decode(String.self, forKey: .mcVersion)
        loaderVersion = try c.decodeIfPresent(String.self, forKey: .loaderVersion)
        javaMajor = try c.decodeIfPresent(Int.self, forKey: .javaMajor) ?? 21
        maxMemoryMB = try c.decodeIfPresent(Int.self, forKey: .maxMemoryMB) ?? 2048
        minMemoryMB = try c.decodeIfPresent(Int.self, forKey: .minMemoryMB) ?? 512
        optimizedFlags = try c.decodeIfPresent(Bool.self, forKey: .optimizedFlags) ?? true
        extraJVMArgs = try c.decodeIfPresent(String.self, forKey: .extraJVMArgs) ?? ""
        launchArgs = try c.decodeIfPresent([String].self, forKey: .launchArgs) ?? ["-jar", "server.jar"]
        installed = try c.decodeIfPresent(Bool.self, forKey: .installed) ?? false
        autoRestart = try c.decodeIfPresent(Bool.self, forKey: .autoRestart) ?? true
        backupEnabled = try c.decodeIfPresent(Bool.self, forKey: .backupEnabled) ?? false
        backupIntervalHours = try c.decodeIfPresent(Int.self, forKey: .backupIntervalHours) ?? 6
        backupKeep = try c.decodeIfPresent(Int.self, forKey: .backupKeep) ?? 10
        backupIncludeAll = try c.decodeIfPresent(Bool.self, forKey: .backupIncludeAll) ?? false
        upnpOnStart = try c.decodeIfPresent(Bool.self, forKey: .upnpOnStart) ?? false
        biome = try? c.decodeIfPresent(BannerBiome.self, forKey: .biome)
        modpackName = try c.decodeIfPresent(String.self, forKey: .modpackName)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }

    static let fileName = "blockhost.json"

    static func load(from dir: URL) throws -> ServerConfig {
        let data = try Data(contentsOf: dir.appendingPathComponent(fileName))
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try dec.decode(ServerConfig.self, from: data)
    }

    func save(to dir: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        try enc.encode(self).write(to: dir.appendingPathComponent(Self.fileName), options: .atomic)
    }
}

// MARK: - Ошибки

struct AppError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
