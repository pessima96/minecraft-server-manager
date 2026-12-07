import Foundation
import os

enum Modrinth {
    static let api = "https://api.modrinth.com/v2"

    struct Hit: Decodable, Identifiable, Hashable {
        let project_id: String
        let slug: String?
        let title: String
        let description: String
        let author: String?
        let downloads: Int
        let icon_url: String?
        let project_type: String?
        let server_side: String?
        let versions: [String]?
        var id: String { project_id }
        var iconURL: URL? { icon_url.flatMap(URL.init(string:)) }
    }

    struct SearchResult: Decodable {
        let hits: [Hit]
        let total_hits: Int
        let offset: Int
    }

    struct File: Decodable {
        let url: URL
        let filename: String
        let primary: Bool
        let hashes: [String: String]
        let size: Int?
    }

    struct Dependency: Decodable {
        let project_id: String?
        let version_id: String?
        let dependency_type: String
    }

    struct Version: Decodable, Identifiable, Hashable {
        static func == (a: Version, b: Version) -> Bool { a.id == b.id }
        func hash(into h: inout Hasher) { h.combine(id) }
        let id: String
        let project_id: String
        let name: String
        let version_number: String
        let game_versions: [String]
        let loaders: [String]
        let files: [File]
        let dependencies: [Dependency]
        let version_type: String?
        var primaryFile: File? { files.first(where: { $0.primary }) ?? files.first }
    }

    struct Project: Decodable {
        let id: String
        let title: String
        let icon_url: String?
        let server_side: String?
    }

    enum Sort: String, CaseIterable, Identifiable {
        case relevance, downloads, updated, newest
        var id: String { rawValue }
        var title: String {
            switch self {
            case .relevance: return tr("По релевантности", "Relevance")
            case .downloads: return tr("По загрузкам", "Downloads")
            case .updated: return tr("Недавно обновлённые", "Recently updated")
            case .newest: return tr("Новые", "Newest")
            }
        }
    }

    static func search(query: String, projectType: String, loaders: [String], mcVersion: String?,
                       serverOnly: Bool, sort: Sort, offset: Int, limit: Int = 20) async throws -> SearchResult {
        var facets: [[String]] = [["project_type:\(projectType)"]]
        if !loaders.isEmpty { facets.append(loaders.map { "categories:\($0)" }) }
        if let mcVersion { facets.append(["versions:\(mcVersion)"]) }
        if serverOnly { facets.append(["server_side:required", "server_side:optional"]) }
        let facetsJSON = String(decoding: try JSONSerialization.data(withJSONObject: facets), as: UTF8.self)
        var c = URLComponents(string: api + "/search")!
        c.queryItems = [
            .init(name: "query", value: query),
            .init(name: "facets", value: facetsJSON),
            .init(name: "index", value: sort.rawValue),
            .init(name: "offset", value: String(offset)),
            .init(name: "limit", value: String(limit)),
        ]
        return try await HTTP.json(SearchResult.self, c.url!)
    }

    static func versions(project: String, loaders: [String]?, mcVersion: String?) async throws -> [Version] {
        var c = URLComponents(string: api + "/project/\(project)/version")!
        var items: [URLQueryItem] = []
        if let loaders, !loaders.isEmpty {
            items.append(.init(name: "loaders", value: String(decoding: try JSONSerialization.data(withJSONObject: loaders), as: UTF8.self)))
        }
        if let mcVersion {
            items.append(.init(name: "game_versions", value: "[\"\(mcVersion)\"]"))
        }
        c.queryItems = items.isEmpty ? nil : items
        return try await HTTP.json([Version].self, c.url!)
    }

    static func version(id: String) async throws -> Version {
        try await HTTP.json(Version.self, URL(string: api + "/version/\(id)")!)
    }

    static func project(_ id: String) async throws -> Project {
        try await HTTP.json(Project.self, URL(string: api + "/project/\(id)")!)
    }
}

// MARK: - Установленные моды/плагины

struct ContentMeta: Codable {
    var projectId: String
    var versionId: String
    var title: String
    var version: String
    var iconURL: String?
}

/// Ход установки мода или плагина из каталога: что качается сейчас (сам проект или его зависимость),
/// доля 0...1 (nil, пока размер неизвестен) и скорость.
struct ContentInstallProgress: Sendable, Equatable {
    var title: String
    var fraction: Double?
    var bytesPerSecond: Double?

    var detail: String {
        var parts: [String] = []
        if let fraction { parts.append("\(Int((fraction * 100).rounded()))%") }
        if let bytesPerSecond, bytesPerSecond > 0 { parts.append(formatSpeed(bytesPerSecond)) }
        return parts.isEmpty ? tr("Подготовка…", "Preparing…") : parts.joined(separator: " · ")
    }
}

struct InstalledContent: Identifiable, Hashable {
    let fileName: String
    let enabled: Bool
    let size: Int64
    var meta: ContentMetaBox?
    var id: String { fileName }
    var baseName: String { enabled ? fileName : String(fileName.dropLast(".disabled".count)) }
    var title: String { meta?.value.title ?? baseName.replacingOccurrences(of: ".jar", with: "") }
}

/// Обёртка, чтобы InstalledContent оставался Hashable.
struct ContentMetaBox: Hashable {
    let value: ContentMeta
    static func == (a: Self, b: Self) -> Bool { a.value.projectId == b.value.projectId && a.value.versionId == b.value.versionId }
    func hash(into h: inout Hasher) { h.combine(value.projectId); h.combine(value.versionId) }
}

enum ContentManager {
    static let metaFile = "blockhost-content.json"

    static func loadMeta(_ dir: URL) -> [String: ContentMeta] {
        guard let d = try? Data(contentsOf: dir.appendingPathComponent(metaFile)) else { return [:] }
        return (try? JSONDecoder().decode([String: ContentMeta].self, from: d)) ?? [:]
    }

    static func saveMeta(_ meta: [String: ContentMeta], _ dir: URL) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(meta).write(to: dir.appendingPathComponent(metaFile), options: .atomic)
    }

    static func list(serverDir: URL, kind: ContentKind) -> [InstalledContent] {
        let folder = serverDir.appendingPathComponent(kind.folder)
        let meta = loadMeta(serverDir)
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey]) else { return [] }
        return files.compactMap { u -> InstalledContent? in
            let n = u.lastPathComponent
            let enabled = n.hasSuffix(".jar")
            guard enabled || n.hasSuffix(".jar.disabled") else { return nil }
            let base = enabled ? n : String(n.dropLast(".disabled".count))
            let size = Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            return InstalledContent(fileName: n, enabled: enabled, size: size, meta: meta[base].map(ContentMetaBox.init))
        }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    static func setEnabled(_ item: InstalledContent, _ on: Bool, serverDir: URL, kind: ContentKind) throws {
        let folder = serverDir.appendingPathComponent(kind.folder)
        let src = folder.appendingPathComponent(item.fileName)
        let dst = folder.appendingPathComponent(on ? item.baseName : item.baseName + ".disabled")
        guard src != dst else { return }
        try FileManager.default.moveItem(at: src, to: dst)
    }

    static func remove(_ item: InstalledContent, serverDir: URL, kind: ContentKind) throws {
        let folder = serverDir.appendingPathComponent(kind.folder)
        try FileManager.default.trashItem(at: folder.appendingPathComponent(item.fileName), resultingItemURL: nil)
        var meta = loadMeta(serverDir)
        meta[item.baseName] = nil
        saveMeta(meta, serverDir)
    }

    static func importJar(_ src: URL, serverDir: URL, kind: ContentKind) throws {
        let folder = serverDir.appendingPathComponent(kind.folder)
        try Paths.ensureDir(folder)
        let dst = folder.appendingPathComponent(src.lastPathComponent)
        if FileManager.default.fileExists(atPath: dst.path) { try FileManager.default.removeItem(at: dst) }
        try FileManager.default.copyItem(at: src, to: dst)
    }

    static func installedProjectIds(_ serverDir: URL) -> Set<String> {
        Set(loadMeta(serverDir).values.map(\.projectId))
    }

    /// Ставит последнюю подходящую версию проекта и его обязательные зависимости.
    /// Возвращает названия установленного.
    static func install(projectId: String, title: String?, iconURL: String?, serverDir: URL, core: ServerCore, mcVersion: String,
                        progress: @escaping @Sendable (ContentInstallProgress) -> Void) async throws -> [String] {
        guard let kind = core.contentKind else { return [] }
        var installed = installedProjectIds(serverDir)
        var queue: [(String, String?, String?)] = [(projectId, title, iconURL)]
        var done: [String] = []
        var first = true
        while !queue.isEmpty {
            let (pid, t, icon) = queue.removeFirst()
            if installed.contains(pid) && !first { continue }
            let versions = try await Modrinth.versions(project: pid, loaders: core.modrinthLoaders, mcVersion: mcVersion)
            guard let v = versions.first(where: { $0.version_type == "release" }) ?? versions.first, let file = v.primaryFile else {
                if first {
                    throw AppError(tr("Нет версии для \(core.displayName) \(mcVersion).", "No version for \(core.displayName) \(mcVersion)."))
                }
                continue
            }
            var projTitle = t
            var projIcon = icon
            if projTitle == nil, let p = try? await Modrinth.project(pid) {
                projTitle = p.title
                projIcon = p.icon_url
                if core.contentKind == .mods, p.server_side == "unsupported" { first = false; continue }
            }
            let name = projTitle ?? file.filename
            progress(ContentInstallProgress(title: name, fraction: 0, bytesPerSecond: nil))
            let folder = serverDir.appendingPathComponent(kind.folder)
            // Удаляем старую версию этого же проекта.
            var meta = loadMeta(serverDir)
            for (fname, m) in meta where m.projectId == pid {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(fname))
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(fname + ".disabled"))
                meta[fname] = nil
            }
            guard let dest = Paths.safeJoin(folder, file.filename) else { continue }
            let total = Int64(file.size ?? 0)
            let meter = OSAllocatedUnfairLock(initialState: SpeedMeter())
            try await HTTP.download(file.url, to: dest, sha1: file.hashes["sha1"], bytes: { got in
                let speed = meter.withLock { $0.add(got) }
                let fraction = total > 0 ? min(1, Double(got) / Double(total)) : nil
                progress(ContentInstallProgress(title: name, fraction: fraction, bytesPerSecond: speed))
            })
            progress(ContentInstallProgress(title: name, fraction: 1, bytesPerSecond: nil))
            meta[file.filename] = ContentMeta(projectId: pid, versionId: v.id, title: projTitle ?? file.filename, version: v.version_number, iconURL: projIcon)
            saveMeta(meta, serverDir)
            installed.insert(pid)
            done.append(projTitle ?? file.filename)
            for dep in v.dependencies where dep.dependency_type == "required" {
                if let dp = dep.project_id, !installed.contains(dp) { queue.append((dp, nil, nil)) }
            }
            first = false
        }
        return done
    }
}
