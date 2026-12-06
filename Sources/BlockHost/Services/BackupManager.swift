import Foundation

struct BackupInfo: Identifiable, Hashable {
    let url: URL
    let date: Date
    let size: Int64
    var id: String { url.path }
    var name: String { url.deletingPathExtension().lastPathComponent }
}

enum BackupManager {
    static func folder(_ serverDir: URL) -> URL { serverDir.appendingPathComponent("backups", isDirectory: true) }

    /// Папки мира: world, world_nether, world_the_end (последние две — у Paper/Purpur).
    static func worldFolders(serverDir: URL, levelName: String) -> [String] {
        let fm = FileManager.default
        return [levelName, levelName + "_nether", levelName + "_the_end"].filter {
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: serverDir.appendingPathComponent($0).path, isDirectory: &isDir) && isDir.boolValue
        }
    }

    static func list(serverDir: URL) -> [BackupInfo] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: folder(serverDir), includingPropertiesForKeys: [.fileSizeKey, .creationDateKey]) else { return [] }
        return files.filter { $0.pathExtension == "zip" }.compactMap { u in
            let v = try? u.resourceValues(forKeys: [.fileSizeKey, .creationDateKey])
            return BackupInfo(url: u, date: v?.creationDate ?? .distantPast, size: Int64(v?.fileSize ?? 0))
        }.sorted { $0.date > $1.date }
    }

    static func create(serverDir: URL, levelName: String, includeAll: Bool) async throws -> URL {
        let dest = folder(serverDir)
        try Paths.ensureDir(dest)
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let name = (includeAll ? "full_" : "world_") + df.string(from: Date()) + ".zip"
        let out = dest.appendingPathComponent(name)

        var args = ["-r", "-q", "-y", out.path]
        if includeAll {
            args.append(".")
            args += ["-x", "backups/*", "libraries/*", "cache/*", "logs/*", "versions/*", "crash-reports/*", "*.lock"]
        } else {
            let worlds = worldFolders(serverDir: serverDir, levelName: levelName)
            guard !worlds.isEmpty else { throw AppError(tr("Мир ещё не создан — запустите сервер хотя бы раз.", "World doesn't exist yet — start the server once first.")) }
            args += worlds
            args += ["-x", "*/session.lock"]
        }
        let r = try await Shell.run("/usr/bin/zip", args, cwd: serverDir)
        // zip возвращает 12, если нечего добавлять, 18 — если какой-то файл не прочитан (это не критично).
        guard r.status == 0 || r.status == 18 else {
            try? FileManager.default.removeItem(at: out)
            throw AppError("zip exit \(r.status): \(r.output.suffix(300))")
        }
        return out
    }

    static func restore(_ backup: BackupInfo, serverDir: URL, levelName: String) async throws {
        let fm = FileManager.default
        // Предварительно убираем текущий мир в корзину (можно вернуть из Корзины).
        for w in worldFolders(serverDir: serverDir, levelName: levelName) {
            try? fm.trashItem(at: serverDir.appendingPathComponent(w), resultingItemURL: nil)
        }
        try await Shell.check("/usr/bin/ditto", ["-x", "-k", backup.url.path, serverDir.path])
    }

    static func prune(serverDir: URL, keep: Int) {
        let all = list(serverDir: serverDir)
        guard keep > 0, all.count > keep else { return }
        for b in all.dropFirst(keep) { try? FileManager.default.removeItem(at: b.url) }
    }

    /// Сброс мира: папки уходят в Корзину.
    static func resetWorld(serverDir: URL, levelName: String) throws {
        let fm = FileManager.default
        for w in worldFolders(serverDir: serverDir, levelName: levelName) {
            try fm.trashItem(at: serverDir.appendingPathComponent(w), resultingItemURL: nil)
        }
    }

    /// Импорт папки мира (с level.dat) как основного мира.
    static func importWorld(from src: URL, serverDir: URL, levelName: String) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: src.appendingPathComponent("level.dat").path) else {
            throw AppError(tr("В выбранной папке нет level.dat — это не мир Minecraft.", "Selected folder has no level.dat — not a Minecraft world."))
        }
        try resetWorld(serverDir: serverDir, levelName: levelName)
        try fm.copyItem(at: src, to: serverDir.appendingPathComponent(levelName))
    }
}
