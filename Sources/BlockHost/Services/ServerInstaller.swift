import Foundation

/// Начальные настройки, выбранные в мастере создания.
struct InitialSettings {
    var port: Int = 25565
    var motd: String = "A BlockHost Server"
    var maxPlayers: Int = 20
    var gamemode: String = "survival"
    var difficulty: String = "normal"
    var onlineMode: Bool = true
    var seed: String = ""
    var acceptEULA: Bool = false
}

enum ServerInstaller {
    typealias Progress = @Sendable (String, Double?) -> Void
    typealias Log = @Sendable (String) -> Void

    /// Скачивает ядро и подготавливает папку сервера. Возвращает обновлённый конфиг.
    @MainActor
    static func install(config: ServerConfig, dir: URL, progress: @escaping Progress, log: @escaping Log) async throws -> ServerConfig {
        var cfg = config
        try Paths.ensureDir(dir)

        // 1. Java под эту версию Minecraft
        progress(tr("Определяем нужную Java…", "Determining required Java…"), nil)
        cfg.javaMajor = await VersionService.shared.javaMajor(for: cfg.mcVersion)
        log("Java \(cfg.javaMajor) required for Minecraft \(cfg.mcVersion)")
        let java = try await JavaManager.shared.ensure(cfg.javaMajor, progress: progress)
        log("Java: \(java.path)")

        // 2. Ядро
        let jar = dir.appendingPathComponent("server.jar")
        switch cfg.core {
        case .vanilla:
            progress(tr("Получаем ссылку на сервер Mojang…", "Fetching Mojang server link…"), nil)
            let v = try await VersionService.shared.mojangVersion(cfg.mcVersion)
            guard let server = v.downloads.server else {
                throw AppError(tr("Для версии \(cfg.mcVersion) нет серверного jar", "No server jar for \(cfg.mcVersion)"))
            }
            try await HTTP.download(server.url, to: jar, sha1: server.sha1) { p in progress(tr("Скачивание сервера…", "Downloading server…"), p) }
            cfg.launchArgs = ["-jar", "server.jar"]

        case .paper:
            progress(tr("Ищем последнюю сборку Paper…", "Finding latest Paper build…"), nil)
            let d = try await VersionService.shared.paperDownload(mc: cfg.mcVersion)
            log("Paper build \(d.build)")
            try await HTTP.download(d.url, to: jar, sha256: d.sha256) { p in progress(tr("Скачивание Paper…", "Downloading Paper…"), p) }
            cfg.loaderVersion = d.build
            cfg.launchArgs = ["-jar", "server.jar"]

        case .purpur:
            let url = URL(string: "https://api.purpurmc.org/v2/purpur/\(cfg.mcVersion)/latest/download")!
            try await HTTP.download(url, to: jar) { p in progress(tr("Скачивание Purpur…", "Downloading Purpur…"), p) }
            cfg.launchArgs = ["-jar", "server.jar"]

        case .fabric:
            var loader = cfg.loaderVersion
            if loader == nil {
                loader = try await VersionService.shared.loaderVersions(for: .fabric, mc: cfg.mcVersion).first(where: { $0.recommended })?.id
            }
            guard let loader else { throw AppError(tr("Fabric не поддерживает \(cfg.mcVersion)", "Fabric doesn't support \(cfg.mcVersion)")) }
            cfg.loaderVersion = loader
            let url = try await VersionService.shared.fabricServerJarURL(mc: cfg.mcVersion, loader: loader)
            // Лаунчер Fabric ищет ванильный сервер в server.jar, поэтому сам лаунчер кладём под другим именем.
            try await HTTP.download(url, to: dir.appendingPathComponent("fabric-server-launch.jar")) { p in progress(tr("Скачивание Fabric…", "Downloading Fabric…"), p) }
            cfg.launchArgs = ["-jar", "fabric-server-launch.jar"]
            // Сразу скачиваем ванильный сервер (иначе Fabric докачает его при первом запуске).
            if let v = try? await VersionService.shared.mojangVersion(cfg.mcVersion), let s = v.downloads.server {
                try? await HTTP.download(s.url, to: jar, sha1: s.sha1) { p in
                    progress(tr("Скачивание Minecraft…", "Downloading Minecraft…"), p)
                }
            }

        case .forge, .neoforge:
            var loader = cfg.loaderVersion
            if loader == nil {
                loader = try await VersionService.shared.loaderVersions(for: cfg.core, mc: cfg.mcVersion).first(where: { $0.recommended })?.id
            }
            guard let loader else { throw AppError(tr("\(cfg.core.displayName) не поддерживает \(cfg.mcVersion)", "\(cfg.core.displayName) doesn't support \(cfg.mcVersion)")) }
            cfg.loaderVersion = loader
            let installerURL: URL
            if cfg.core == .forge {
                installerURL = URL(string: "https://maven.minecraftforge.net/net/minecraftforge/forge/\(loader)/forge-\(loader)-installer.jar")!
            } else {
                installerURL = URL(string: "https://maven.neoforged.net/releases/net/neoforged/neoforge/\(loader)/neoforge-\(loader)-installer.jar")!
            }
            let installer = dir.appendingPathComponent("installer.jar")
            let coreName = cfg.core.displayName
            try await HTTP.download(installerURL, to: installer) { p in progress(tr("Скачивание установщика \(coreName)…", "Downloading \(coreName) installer…"), p) }
            progress(tr("Установка \(cfg.core.displayName) (это может занять пару минут)…", "Installing \(cfg.core.displayName) (may take a couple of minutes)…"), nil)
            let r = try await Shell.run(java.path, ["-jar", "installer.jar", "--installServer"], cwd: dir, onLine: log)
            try? FileManager.default.removeItem(at: installer)
            try? FileManager.default.removeItem(at: dir.appendingPathComponent("installer.jar.log"))
            guard r.status == 0 else {
                throw AppError(tr("Установщик завершился с ошибкой (код \(r.status)). Подробности в журнале.",
                                  "Installer failed (exit \(r.status)). See the log for details."))
            }
            cfg.launchArgs = try detectForgeLaunch(dir: dir, core: cfg.core)
            log("Launch args: \(cfg.launchArgs.joined(separator: " "))")
        }

        cfg.installed = true
        try cfg.save(to: dir)
        return cfg
    }

    /// Разбирает run.sh, который создаёт установщик Forge/NeoForge, либо ищет forge-*.jar для старых версий.
    static func detectForgeLaunch(dir: URL, core: ServerCore) throws -> [String] {
        let fm = FileManager.default
        let runSh = dir.appendingPathComponent("run.sh")
        if let text = try? String(contentsOf: runSh, encoding: .utf8) {
            let cmd = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                .last(where: { !$0.hasPrefix("#") && ($0.hasPrefix("java ") || $0.contains(" java ")) })
            if let cmd {
                var tokens = cmd.split(separator: " ").map(String.init)
                if let j = tokens.firstIndex(where: { $0 == "java" || $0.hasSuffix("/java") }) { tokens.removeFirst(j + 1) }
                tokens.removeAll { $0.hasPrefix("@user_jvm_args") || $0.contains("$@") || $0 == "nogui" || $0 == "--nogui" }
                if !tokens.isEmpty { return tokens }
            }
        }
        // Старые версии: forge-1.12.2-xxx.jar / forge-1.16.5-xxx.jar
        let files = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        let prefix = core == .forge ? "forge-" : "neoforge-"
        if let jar = files.filter({ $0.hasPrefix(prefix) && $0.hasSuffix(".jar") && !$0.contains("installer") })
            .sorted(by: { $0.count < $1.count }).first {
            return ["-jar", jar]
        }
        throw AppError(tr("Не удалось определить способ запуска после установки", "Could not detect launch command after install"))
    }

    /// eula.txt и стартовый server.properties.
    static func writeInitialFiles(dir: URL, settings: InitialSettings) throws {
        if settings.acceptEULA { try writeEULA(dir: dir) }
        let url = dir.appendingPathComponent("server.properties")
        var props = PropertiesFile(url: url)
        props["server-port"] = String(settings.port)
        props["query.port"] = String(settings.port)
        props["motd"] = settings.motd
        props["max-players"] = String(settings.maxPlayers)
        props["gamemode"] = settings.gamemode
        props["difficulty"] = settings.difficulty
        props["online-mode"] = settings.onlineMode ? "true" : "false"
        if !settings.seed.isEmpty { props["level-seed"] = settings.seed }
        try props.save(to: url)
    }

    /// Записывается только после того, как пользователь сам отметил согласие с EULA в интерфейсе.
    static func writeEULA(dir: URL) throws {
        let df = ISO8601DateFormatter()
        let text = "#By changing the setting below to TRUE you are indicating your agreement to our EULA (https://aka.ms/MinecraftEULA).\n#Accepted by the user in BlockHost \(df.string(from: Date()))\neula=true\n"
        try text.write(to: dir.appendingPathComponent("eula.txt"), atomically: true, encoding: .utf8)
    }

    static func eulaAccepted(dir: URL) -> Bool {
        guard let t = try? String(contentsOf: dir.appendingPathComponent("eula.txt"), encoding: .utf8) else { return false }
        return t.range(of: "eula=true", options: .caseInsensitive) != nil
    }
}
