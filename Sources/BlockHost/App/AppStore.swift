import Foundation
import Observation
import AppKit

enum Route: Hashable {
    case home
    case server(UUID)
    case create
    case settings
}

/// Глобальное состояние: список серверов, навигация, настройки приложения.
@MainActor
@Observable
final class AppStore {
    static let shared = AppStore()

    var servers: [ServerRuntime] = []
    var route: Route = .home
    var alert: String?

    var serversRoot: URL {
        didSet { UserDefaults.standard.set(serversRoot.path, forKey: "serversRoot") }
    }
    var defaultMemoryMB: Int {
        didSet { UserDefaults.standard.set(defaultMemoryMB, forKey: "defaultMemoryMB") }
    }
    var showMenuBarIcon: Bool {
        didSet { UserDefaults.standard.set(showMenuBarIcon, forKey: "showMenuBarIcon") }
    }

    private init() {
        let d = UserDefaults.standard
        serversRoot = d.string(forKey: "serversRoot").map { URL(fileURLWithPath: $0, isDirectory: true) } ?? Paths.defaultServersRoot
        let mem = d.integer(forKey: "defaultMemoryMB")
        defaultMemoryMB = mem > 0 ? mem : min(4096, max(1024, ProcessStats.physicalMemoryMB / 4 / 512 * 512))
        showMenuBarIcon = d.object(forKey: "showMenuBarIcon") as? Bool ?? true
        loadServers()
    }

    var runningCount: Int { servers.filter { $0.state.isActive }.count }

    func server(_ id: UUID) -> ServerRuntime? { servers.first { $0.id == id } }

    func loadServers() {
        try? Paths.ensureDir(serversRoot)
        let fm = FileManager.default
        let dirs = (try? fm.contentsOfDirectory(at: serversRoot, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        var list: [ServerRuntime] = []
        for d in dirs {
            if let existing = servers.first(where: { $0.dir.standardizedFileURL == d.standardizedFileURL }) {
                list.append(existing)
                continue
            }
            guard let cfg = try? ServerConfig.load(from: d) else { continue }
            let rt = ServerRuntime(config: cfg, dir: d)
            if !cfg.installed { rt.state = .installFailed(tr("Установка не была завершена.", "Installation was not finished.")) }
            list.append(rt)
        }
        // Активные серверы, папки которых больше не в списке, не теряем.
        for s in servers where s.state.isActive && !list.contains(where: { $0 === s }) { list.append(s) }
        servers = list.sorted { $0.config.createdAt < $1.config.createdAt }
        if case .server(let id) = route, server(id) == nil { route = servers.first.map { .server($0.id) } ?? .home }
        if route == .home, let f = servers.first { route = .server(f.id) }
    }

    private func uniqueDir(for name: String) -> URL {
        let base = Paths.folderName(for: name)
        var url = serversRoot.appendingPathComponent(base, isDirectory: true)
        var i = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = serversRoot.appendingPathComponent("\(base) \(i)", isDirectory: true)
            i += 1
        }
        return url
    }

    // MARK: - Создание

    @discardableResult
    func createServer(name: String, core: ServerCore, mcVersion: String, loaderVersion: String?,
                      memoryMB: Int, settings: InitialSettings, mrpack: URL? = nil, modpackName: String? = nil) -> ServerRuntime? {
        do {
            try Paths.ensureDir(serversRoot)
            let dir = uniqueDir(for: name)
            try Paths.ensureDir(dir)
            var cfg = ServerConfig(name: name, core: core, mcVersion: mcVersion, loaderVersion: loaderVersion)
            cfg.maxMemoryMB = memoryMB
            cfg.minMemoryMB = min(1024, memoryMB / 2)
            cfg.modpackName = modpackName
            try cfg.save(to: dir)
            try ServerInstaller.writeInitialFiles(dir: dir, settings: settings)
            if let mrpack {
                try FileManager.default.copyItem(at: mrpack, to: dir.appendingPathComponent("modpack.mrpack"))
            }
            let rt = ServerRuntime(config: cfg, dir: dir)
            servers.append(rt)
            route = .server(rt.id)
            Task { await install(rt) }
            return rt
        } catch {
            alert = tr("Не удалось создать сервер: ", "Failed to create server: ") + error.localizedDescription
            return nil
        }
    }

    /// Создание сервера из .mrpack: читает индекс, затем ставит ядро и моды.
    func createFromMrpack(_ file: URL, memoryMB: Int, settings: InitialSettings, nameOverride: String? = nil) async {
        do {
            let (idx, tmp) = try await MrpackImporter.readIndex(file)
            defer { try? FileManager.default.removeItem(at: tmp) }
            let plan = try await MrpackImporter.plan(idx)
            let name = (nameOverride?.isEmpty == false ? nameOverride! : plan.name)
            createServer(name: name, core: plan.core, mcVersion: plan.mcVersion, loaderVersion: plan.loaderVersion,
                         memoryMB: memoryMB, settings: settings, mrpack: file, modpackName: plan.name)
        } catch {
            alert = error.localizedDescription
        }
    }

    func install(_ rt: ServerRuntime) async {
        rt.state = .installing
        rt.installStep = tr("Подготовка…", "Preparing…")
        rt.installProgress = nil
        rt.appendSystem(tr("Установка \(rt.config.core.displayName) \(rt.config.mcVersion)…", "Installing \(rt.config.core.displayName) \(rt.config.mcVersion)…"))
        let progress: @Sendable (String, Double?) -> Void = { [weak rt] step, p in
            Task { @MainActor in
                rt?.installStep = step
                rt?.installProgress = p
            }
        }
        let log: @Sendable (String) -> Void = { [weak rt] line in
            Task { @MainActor in rt?.appendInstallLog(line) }
        }
        do {
            var cfg = try await ServerInstaller.install(config: rt.config, dir: rt.dir, progress: progress, log: log)
            let pack = rt.dir.appendingPathComponent("modpack.mrpack")
            if FileManager.default.fileExists(atPath: pack.path) {
                // Пока моды не скачаны, сервер не готов: если приложение закроют посреди загрузки,
                // после перезапуска он должен показать «Установка не была завершена», а не запуститься без модов.
                cfg.installed = false
                try cfg.save(to: rt.dir)
                rt.config = cfg
                let (idx, tmp) = try await MrpackImporter.readIndex(pack)
                defer { try? FileManager.default.removeItem(at: tmp) }
                try await MrpackImporter.installFiles(idx, extracted: tmp, serverDir: rt.dir, progress: progress)
                try? FileManager.default.removeItem(at: pack)
                cfg.installed = true
                try cfg.save(to: rt.dir)
            }
            rt.config = cfg
            rt.installStep = ""
            rt.installProgress = nil
            rt.state = .stopped
            rt.appendSystem(tr("Установка завершена. Нажмите «Запустить».", "Installation complete. Press \"Start\"."))
        } catch {
            rt.state = .installFailed(error.localizedDescription)
            rt.appendSystem(tr("Ошибка установки: ", "Install error: ") + error.localizedDescription)
        }
    }

    // MARK: - Удаление

    func deleteServer(_ rt: ServerRuntime) {
        if rt.state.isActive { rt.forceKill() }
        do {
            try FileManager.default.trashItem(at: rt.dir, resultingItemURL: nil)
        } catch {
            alert = tr("Не удалось удалить папку: ", "Failed to remove folder: ") + error.localizedDescription
            return
        }
        servers.removeAll { $0 === rt }
        route = servers.first.map { .server($0.id) } ?? .home
    }

    func rename(_ rt: ServerRuntime, to name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        rt.config.name = n
        rt.saveConfig()
    }

    // MARK: - Выход

    func stopAll(then done: @escaping () -> Void) {
        let active = servers.filter { $0.state.isActive }
        guard !active.isEmpty else { done(); return }
        active.forEach { $0.stop() }
        func poll(_ attempt: Int) {
            if servers.allSatisfy({ !$0.state.isActive }) || attempt > 150 {
                done()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                MainActor.assumeIsolated { poll(attempt + 1) }
            }
        }
        poll(0)
    }

    func changeServersRoot(_ url: URL) {
        guard servers.allSatisfy({ !$0.state.isActive }) else {
            alert = tr("Сначала остановите все серверы.", "Stop all servers first.")
            return
        }
        serversRoot = url
        servers = []
        loadServers()
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }
}
