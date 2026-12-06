import Foundation

struct LoaderVersion: Identifiable, Hashable {
    /// Полный идентификатор (для Forge — "1.21.11-61.2.5").
    let id: String
    /// Отображаемое имя ("61.2.5").
    let label: String
    let stable: Bool
    var recommended: Bool = false
}

/// Получение списков версий для всех ядер. Ответы кэшируются на время работы приложения.
actor VersionService {
    static let shared = VersionService()

    // MARK: Mojang

    struct MojangManifest: Decodable {
        struct Latest: Decodable { let release: String; let snapshot: String }
        struct Entry: Decodable { let id: String; let type: String; let url: URL }
        let latest: Latest
        let versions: [Entry]
    }

    struct MojangVersion: Decodable {
        struct JavaV: Decodable { let majorVersion: Int }
        struct Artifact: Decodable { let url: URL; let sha1: String; let size: Int? }
        struct Downloads: Decodable { let server: Artifact? }
        let id: String
        let javaVersion: JavaV?
        let downloads: Downloads
    }

    private var manifest: MojangManifest?
    private var manifestFetchedAt = Date.distantPast
    private var manifestIndex: [String: Int] = [:]
    private var mojangVersions: [String: MojangVersion] = [:]
    private var forgeAll: [String]?
    private var forgePromos: [String: String]?
    private var neoAll: [String]?
    private var paperVersions: [String]?
    private var purpurVersions: [String]?
    private var fabricGame: [(String, Bool)]?

    func mojangManifest() async throws -> MojangManifest {
        if let manifest, Date().timeIntervalSince(manifestFetchedAt) < 1800 { return manifest }
        let m = try await HTTP.json(MojangManifest.self, URL(string: "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json")!)
        manifest = m
        manifestFetchedAt = Date()
        manifestIndex = Dictionary(m.versions.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        return m
    }

    func mojangVersion(_ mc: String) async throws -> MojangVersion {
        if let v = mojangVersions[mc] { return v }
        let m = try await mojangManifest()
        guard let entry = m.versions.first(where: { $0.id == mc }) else {
            throw AppError(tr("Версия \(mc) не найдена у Mojang", "Version \(mc) not found in Mojang manifest"))
        }
        let v = try await HTTP.json(MojangVersion.self, entry.url)
        mojangVersions[mc] = v
        return v
    }

    /// Какая Java нужна для версии Minecraft.
    func javaMajor(for mc: String) async -> Int {
        if let v = try? await mojangVersion(mc), let j = v.javaVersion?.majorVersion {
            return JavaManager.normalizeMajor(j)
        }
        return JavaManager.normalizeMajor(Self.guessJava(mc))
    }

    static func guessJava(_ mc: String) -> Int {
        let parts = mc.split(whereSeparator: { $0 == "." || $0 == "-" }).compactMap { Int($0) }
        guard let first = parts.first else { return 21 }
        if first >= 26 { return 25 }
        let minor = parts.count > 1 ? parts[1] : 0
        let patch = parts.count > 2 ? parts[2] : 0
        if minor >= 21 || (minor == 20 && patch >= 5) { return 21 }
        if minor >= 18 { return 17 }
        if minor == 17 { return 17 }
        return 8
    }

    private func sortByManifest(_ list: [String]) async -> [String] {
        _ = try? await mojangManifest()
        let idx = manifestIndex
        return list.enumerated().sorted { a, b in
            let ia = idx[a.element] ?? Int.max, ib = idx[b.element] ?? Int.max
            if ia != ib { return ia < ib }
            return a.offset < b.offset
        }.map(\.element)
    }

    private func isSnapshotId(_ id: String) -> Bool {
        if let t = manifest?.versions.first(where: { $0.id == id })?.type { return t != "release" }
        return id.contains("-") || id.contains("w")
    }

    // MARK: Версии Minecraft для ядра

    func mcVersions(for core: ServerCore, snapshots: Bool) async throws -> [String] {
        switch core {
        case .vanilla:
            let m = try await mojangManifest()
            return m.versions.filter { $0.type == "release" || (snapshots && $0.type == "snapshot") }.map(\.id)

        case .paper:
            if paperVersions == nil {
                struct R: Decodable { let versions: [String: [String]] }
                let r = try await HTTP.json(R.self, URL(string: "https://fill.papermc.io/v3/projects/paper")!)
                paperVersions = await sortByManifest(r.versions.values.flatMap { $0 })
            }
            let all = paperVersions ?? []
            return snapshots ? all : all.filter { !$0.contains("-") }

        case .purpur:
            if purpurVersions == nil {
                struct R: Decodable { let versions: [String] }
                let r = try await HTTP.json(R.self, URL(string: "https://api.purpurmc.org/v2/purpur")!)
                purpurVersions = await sortByManifest(r.versions.reversed())
            }
            let all = purpurVersions ?? []
            return snapshots ? all : all.filter { !$0.contains("-") }

        case .fabric:
            if fabricGame == nil {
                struct G: Decodable { let version: String; let stable: Bool }
                let r = try await HTTP.json([G].self, URL(string: "https://meta.fabricmc.net/v2/versions/game")!)
                fabricGame = r.map { ($0.version, $0.stable) }
            }
            return (fabricGame ?? []).filter { snapshots || $0.1 }.map(\.0)

        case .forge:
            let promos = try await loadForgePromos()
            var mcs = Set<String>()
            for key in promos.keys {
                if key.hasSuffix("-latest") { mcs.insert(String(key.dropLast("-latest".count))) }
            }
            let sorted = await sortByManifest(Array(mcs))
            // Forge до 1.5 не поддерживает установку сервера через инсталлер.
            return sorted.filter { !["1.1", "1.2.3", "1.2.4", "1.2.5", "1.3.2", "1.4.0", "1.4.1", "1.4.2", "1.4.3", "1.4.4", "1.4.5", "1.4.6", "1.4.7"].contains($0) }

        case .neoforge:
            let all = try await loadNeoForge()
            var mcs: [String] = []
            var seen = Set<String>()
            for v in all {
                if let mc = Self.neoForgeMC(v), !seen.contains(mc) { seen.insert(mc); mcs.append(mc) }
            }
            let sorted = await sortByManifest(mcs)
            return snapshots ? sorted : sorted.filter { !isSnapshotId($0) }
        }
    }

    // MARK: Версии лоадеров

    func loaderVersions(for core: ServerCore, mc: String) async throws -> [LoaderVersion] {
        switch core {
        case .vanilla, .paper, .purpur:
            return []
        case .fabric:
            struct L: Decodable { struct Inner: Decodable { let version: String; let stable: Bool }; let loader: Inner }
            let url = URL(string: "https://meta.fabricmc.net/v2/versions/loader/\(mc)")!
            let list = try await HTTP.json([L].self, url)
            var result = list.map { LoaderVersion(id: $0.loader.version, label: $0.loader.version, stable: $0.loader.stable) }
            if let i = result.firstIndex(where: { $0.stable }) { result[i].recommended = true }
            return result
        case .forge:
            let all = try await loadForgeAll()
            let promos = try await loadForgePromos()
            let prefix = mc + "-"
            let rec = promos["\(mc)-recommended"]
            let latest = promos["\(mc)-latest"]
            var result: [LoaderVersion] = all.filter { $0.hasPrefix(prefix) }.map { full in
                let label = String(full.dropFirst(prefix.count))
                return LoaderVersion(id: full, label: label, stable: true)
            }
            result.sort { Self.compareNumeric($0.label, $1.label) > 0 }
            let target = rec ?? latest
            if let target, let i = result.firstIndex(where: { $0.label == target || $0.label.hasPrefix(target + "-") }) {
                result[i].recommended = true
            } else if !result.isEmpty {
                result[0].recommended = true
            }
            return result
        case .neoforge:
            let all = try await loadNeoForge()
            var result = all.filter { Self.neoForgeMC($0) == mc }
                .map { LoaderVersion(id: $0, label: $0, stable: !$0.contains("beta")) }
            result.sort { Self.compareNumeric($0.id, $1.id) > 0 }
            if let i = result.firstIndex(where: { $0.stable }) ?? (result.isEmpty ? nil : 0) { result[i].recommended = true }
            return result
        }
    }

    /// Полная maven-версия Forge по MC и короткой версии (для импорта модпаков).
    func forgeFullVersion(mc: String, forge: String) async -> String {
        if let all = try? await loadForgeAll() {
            if let exact = all.first(where: { $0 == "\(mc)-\(forge)" }) { return exact }
            if let pref = all.first(where: { $0.hasPrefix("\(mc)-\(forge)-") }) { return pref }
        }
        return "\(mc)-\(forge)"
    }

    private func loadForgePromos() async throws -> [String: String] {
        if let forgePromos { return forgePromos }
        struct P: Decodable { let promos: [String: String] }
        let p = try await HTTP.json(P.self, URL(string: "https://files.minecraftforge.net/net/minecraftforge/forge/promotions_slim.json")!)
        forgePromos = p.promos
        return p.promos
    }

    private func loadForgeAll() async throws -> [String] {
        if let forgeAll { return forgeAll }
        let xml = try await HTTP.string(URL(string: "https://maven.minecraftforge.net/net/minecraftforge/forge/maven-metadata.xml")!)
        let list = Self.mavenVersions(xml)
        forgeAll = list
        return list
    }

    private func loadNeoForge() async throws -> [String] {
        if let neoAll { return neoAll }
        let xml = try await HTTP.string(URL(string: "https://maven.neoforged.net/releases/net/neoforged/neoforge/maven-metadata.xml")!)
        let list = Self.mavenVersions(xml).filter { !$0.contains("alpha") && !$0.contains("+") && !$0.contains("craftmine") }
        neoAll = list
        return list
    }

    static func mavenVersions(_ xml: String) -> [String] {
        var out: [String] = []
        var rest = xml[...]
        while let s = rest.range(of: "<version>"), let e = rest.range(of: "</version>", range: s.upperBound..<rest.endIndex) {
            out.append(String(rest[s.upperBound..<e.lowerBound]).trimmingCharacters(in: .whitespaces))
            rest = rest[e.upperBound...]
        }
        return out
    }

    /// 21.1.77 → 1.21.1; 21.0.5 → 1.21; 26.1.2.127 → 26.1.2; 26.3.0.107 → 26.3
    static func neoForgeMC(_ v: String) -> String? {
        let base = v.split(separator: "-").first.map(String.init) ?? v
        let p = base.split(separator: ".").compactMap { Int($0) }
        guard p.count >= 3 else { return nil }
        if p[0] >= 25 {
            guard p.count >= 4 else { return nil }
            return p[2] == 0 ? "\(p[0]).\(p[1])" : "\(p[0]).\(p[1]).\(p[2])"
        }
        return p[1] == 0 ? "1.\(p[0])" : "1.\(p[0]).\(p[1])"
    }

    /// Сравнение версий по числовым компонентам: >0 если a новее.
    static func compareNumeric(_ a: String, _ b: String) -> Int {
        let pa = a.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        let pb = b.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y ? 1 : -1 }
        }
        return 0
    }

    // MARK: Ссылки на скачивание

    func paperDownload(mc: String) async throws -> (url: URL, sha256: String?, build: String) {
        struct Build: Decodable {
            struct DL: Decodable { struct C: Decodable { let sha256: String? }; let name: String; let url: URL; let checksums: C? }
            let id: Int
            let downloads: [String: DL]
        }
        let b = try await HTTP.json(Build.self, URL(string: "https://fill.papermc.io/v3/projects/paper/versions/\(mc)/builds/latest")!)
        guard let dl = b.downloads["server:default"] ?? b.downloads.values.first else {
            throw AppError(tr("Для Paper \(mc) нет сборок", "No Paper builds for \(mc)"))
        }
        return (dl.url, dl.checksums?.sha256, String(b.id))
    }

    func fabricServerJarURL(mc: String, loader: String) async throws -> URL {
        struct I: Decodable { let version: String; let stable: Bool }
        let installers = try await HTTP.json([I].self, URL(string: "https://meta.fabricmc.net/v2/versions/installer")!)
        guard let inst = installers.first(where: { $0.stable }) ?? installers.first else {
            throw AppError("Fabric installer not found")
        }
        return URL(string: "https://meta.fabricmc.net/v2/versions/loader/\(mc)/\(loader)/\(inst.version)/server/jar")!
    }
}
