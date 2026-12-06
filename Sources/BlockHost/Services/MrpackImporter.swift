import Foundation

/// Импорт модпаков Modrinth (.mrpack): определяет ядро/версии, качает моды, копирует overrides.
enum MrpackImporter {
    struct Index: Decodable {
        struct Env: Decodable { let client: String?; let server: String? }
        struct F: Decodable {
            let path: String
            let hashes: [String: String]
            let env: Env?
            let downloads: [URL]
            let fileSize: Int?
        }
        let formatVersion: Int
        let game: String
        let versionId: String
        let name: String
        let summary: String?
        let files: [F]
        let dependencies: [String: String]
    }

    struct Plan {
        let name: String
        let packVersion: String
        let core: ServerCore
        let mcVersion: String
        let loaderVersion: String?
        let serverFiles: Int
    }

    static func readIndex(_ mrpack: URL) async throws -> (Index, URL) {
        let tmp = try Paths.makeTempDir("mrpack")
        do {
            try await Shell.check("/usr/bin/ditto", ["-x", "-k", mrpack.path, tmp.path])
            let data = try Data(contentsOf: tmp.appendingPathComponent("modrinth.index.json"))
            let idx = try JSONDecoder().decode(Index.self, from: data)
            guard idx.game == "minecraft" else { throw AppError("Unsupported game: \(idx.game)") }
            return (idx, tmp)
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            if error is DecodingError || (error as NSError).domain == NSCocoaErrorDomain {
                throw AppError(tr("Файл не похож на модпак Modrinth (.mrpack).", "This file is not a Modrinth modpack (.mrpack)."))
            }
            throw error
        }
    }

    static func plan(_ idx: Index) async throws -> Plan {
        let deps = idx.dependencies
        guard let mc = deps["minecraft"] else { throw AppError(tr("В модпаке не указана версия Minecraft.", "Modpack has no Minecraft version.")) }
        let core: ServerCore
        var loader: String?
        if let v = deps["neoforge"] {
            core = .neoforge; loader = v
        } else if let v = deps["forge"] {
            core = .forge; loader = await VersionService.shared.forgeFullVersion(mc: mc, forge: v)
        } else if let v = deps["fabric-loader"] {
            core = .fabric; loader = v
        } else if deps["quilt-loader"] != nil {
            throw AppError(tr("Модпаки на Quilt пока не поддерживаются для серверов.", "Quilt modpacks are not supported for servers yet."))
        } else {
            core = .vanilla
        }
        let count = idx.files.filter { $0.env?.server != "unsupported" }.count
        return Plan(name: idx.name, packVersion: idx.versionId, core: core, mcVersion: mc, loaderVersion: loader, serverFiles: count)
    }

    /// Скачивает серверные файлы модпака и копирует overrides в папку сервера.
    static func installFiles(_ idx: Index, extracted: URL, serverDir: URL, progress: @escaping @Sendable (String, Double?) -> Void) async throws {
        let files = idx.files.filter { $0.env?.server != "unsupported" }
        var i = 0
        for f in files {
            i += 1
            guard let dest = Paths.safeJoin(serverDir, f.path), let url = f.downloads.first else { continue }
            progress(tr("Моды: \(i) из \(files.count)", "Mods: \(i) of \(files.count)"), Double(i) / Double(max(1, files.count)))
            var lastError: Error?
            for candidate in f.downloads.isEmpty ? [url] : f.downloads {
                do {
                    try await HTTP.download(candidate, to: dest, sha1: f.hashes["sha1"])
                    lastError = nil
                    break
                } catch { lastError = error }
            }
            if let lastError { throw lastError }
        }
        progress(tr("Копирование настроек модпака…", "Copying modpack configs…"), nil)
        for folder in ["overrides", "server-overrides"] {
            try copyTree(extracted.appendingPathComponent(folder), into: serverDir)
        }
    }

    private static func copyTree(_ src: URL, into dst: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: src.path),
              let e = fm.enumerator(at: src, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { return }
        let base = src.standardizedFileURL.path + "/"
        for case let u as URL in e {
            let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard v?.isRegularFile == true, v?.isSymbolicLink != true else { continue }
            let rel = String(u.standardizedFileURL.path.dropFirst(base.count))
            guard let target = Paths.safeJoin(dst, rel) else { continue }
            try Paths.ensureDir(target.deletingLastPathComponent())
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try fm.copyItem(at: u, to: target)
        }
    }
}
