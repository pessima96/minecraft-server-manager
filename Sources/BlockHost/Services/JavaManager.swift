import Foundation
import Observation

/// Управляет встроенными JRE (Azul Zulu). Java скачивается автоматически под нужную версию Minecraft.
@MainActor
@Observable
final class JavaManager {
    static let shared = JavaManager()

    struct Runtime: Identifiable, Codable {
        let major: Int
        let version: String
        let javaRelPath: String
        var id: Int { major }
    }

    private(set) var runtimes: [Runtime] = []
    private var inflight: [Int: Task<URL, Error>] = [:]

    private init() { refresh() }

    nonisolated static let supportedMajors = [8, 11, 17, 21, 25]

    /// Приводит требуемую версию к ближайшей доступной LTS (16 → 17 и т.п.).
    nonisolated static func normalizeMajor(_ m: Int) -> Int {
        supportedMajors.first(where: { $0 >= m }) ?? m
    }

    nonisolated static var arch: String {
        #if arch(arm64)
        return "aarch64"
        #else
        return "x64"
        #endif
    }

    func refresh() {
        let fm = FileManager.default
        var list: [Runtime] = []
        if let dirs = try? fm.contentsOfDirectory(at: Paths.javaRoot, includingPropertiesForKeys: nil) {
            for d in dirs {
                let marker = d.appendingPathComponent("runtime.json")
                if let data = try? Data(contentsOf: marker), let r = try? JSONDecoder().decode(Runtime.self, from: data),
                   fm.isExecutableFile(atPath: d.appendingPathComponent(r.javaRelPath).path) {
                    list.append(r)
                }
            }
        }
        runtimes = list.sorted { $0.major < $1.major }
    }

    func javaURL(for major: Int) -> URL? {
        guard let r = runtimes.first(where: { $0.major == major }) else { return nil }
        return Paths.javaRoot.appendingPathComponent("\(major)").appendingPathComponent(r.javaRelPath)
    }

    func size(of major: Int) -> Int64 {
        Paths.directorySize(Paths.javaRoot.appendingPathComponent("\(major)"))
    }

    func remove(_ major: Int) {
        try? FileManager.default.removeItem(at: Paths.javaRoot.appendingPathComponent("\(major)"))
        refresh()
    }

    /// Возвращает путь к java, при необходимости скачивая JRE.
    func ensure(_ requested: Int, progress: @escaping @Sendable (String, Double?) -> Void) async throws -> URL {
        let major = Self.normalizeMajor(requested)
        if let u = javaURL(for: major) { return u }
        if let t = inflight[major] { return try await t.value }
        let task = Task<URL, Error> {
            defer { inflight[major] = nil }
            let rt = try await Self.install(major: major, progress: progress)
            refresh()
            guard let u = javaURL(for: rt.major) else { throw AppError("Java \(major) install failed") }
            return u
        }
        inflight[major] = task
        return try await task.value
    }

    private nonisolated static func install(major: Int, progress: @escaping @Sendable (String, Double?) -> Void) async throws -> Runtime {
        struct Pkg: Decodable { let download_url: URL; let name: String; let java_version: [Int] }
        progress(tr("Поиск Java \(major)…", "Looking up Java \(major)…"), nil)
        var pkgs: [Pkg] = []
        for type in ["jre", "jdk"] where pkgs.isEmpty {
            let url = URL(string: "https://api.azul.com/metadata/v1/zulu/packages/?java_version=\(major)&os=macos&arch=\(arch)&archive_type=tar.gz&java_package_type=\(type)&javafx_bundled=false&latest=true&release_status=ga&availability_types=CA&page_size=20")!
            pkgs = (try? await HTTP.json([Pkg].self, url)) ?? []
        }
        guard let pkg = pkgs.max(by: { lexLess($0.java_version, $1.java_version) }) else {
            throw AppError(tr("Не удалось найти Java \(major) для этого Mac", "Could not find Java \(major) for this Mac"))
        }

        try Paths.ensureDir(Paths.javaRoot)
        let archive = Paths.cache.appendingPathComponent(pkg.name)
        try await HTTP.download(pkg.download_url, to: archive) { p in
            progress(tr("Скачивание Java \(major)…", "Downloading Java \(major)…"), p)
        }
        defer { try? FileManager.default.removeItem(at: archive) }

        progress(tr("Распаковка Java \(major)…", "Extracting Java \(major)…"), nil)
        let fm = FileManager.default
        let tmp = Paths.javaRoot.appendingPathComponent(".tmp-\(major)-\(UUID().uuidString.prefix(6))")
        try Paths.ensureDir(tmp)
        try await Shell.check("/usr/bin/tar", ["-xzf", archive.path, "-C", tmp.path])

        let final = Paths.javaRoot.appendingPathComponent("\(major)")
        if fm.fileExists(atPath: final.path) { try fm.removeItem(at: final) }
        try fm.moveItem(at: tmp, to: final)

        guard let rel = findJava(in: final) else {
            throw AppError(tr("В архиве Java не найден исполняемый файл", "Java executable not found in archive"))
        }
        let javaPath = final.appendingPathComponent(rel)
        // Снимаем карантин на всякий случай, чтобы Gatekeeper не блокировал запуск.
        _ = try? await Shell.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", final.path])
        let check = try await Shell.run(javaPath.path, ["-version"])
        guard check.status == 0 else {
            throw AppError(tr("Java не запускается: \(check.output)", "Java fails to start: \(check.output)"))
        }
        let ver = pkg.java_version.map(String.init).joined(separator: ".")
        let rt = Runtime(major: major, version: ver, javaRelPath: rel)
        try JSONEncoder().encode(rt).write(to: final.appendingPathComponent("runtime.json"))
        return rt
    }

    private nonisolated static func lexLess(_ a: [Int], _ b: [Int]) -> Bool {
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x < y }
        }
        return false
    }

    private nonisolated static func findJava(in root: URL) -> String? {
        let fm = FileManager.default
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: nil, options: []) else { return nil }
        var candidates: [String] = []
        let rootPath = root.standardizedFileURL.path + "/"
        for case let u as URL in e where u.lastPathComponent == "java" && u.deletingLastPathComponent().lastPathComponent == "bin" {
            let p = u.standardizedFileURL.path
            if fm.isExecutableFile(atPath: p), p.hasPrefix(rootPath) {
                candidates.append(String(p.dropFirst(rootPath.count)))
            }
        }
        return candidates.first(where: { $0.contains("Contents/Home/bin/java") && !$0.contains("/jre/bin") })
            ?? candidates.sorted { $0.count < $1.count }.first
    }
}
