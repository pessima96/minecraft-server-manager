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

    /// Сколько файлов качать одновременно. CDN Modrinth ограничивает скорость одного соединения
    /// (~0,5 МБ/с), поэтому последовательная загрузка большого модпака тянется десятки минут.
    static let parallelDownloads = 6

    /// Скачивает серверные файлы модпака и копирует overrides в папку сервера.
    /// Уже скачанные файлы с верной контрольной суммой пропускаются, так что повторная установка продолжает с места обрыва.
    static func installFiles(_ idx: Index, extracted: URL, serverDir: URL, progress: @escaping @Sendable (String, Double?) -> Void) async throws {
        var jobs: [DownloadJob] = []
        for f in idx.files where f.env?.server != "unsupported" {
            guard let dest = Paths.safeJoin(serverDir, f.path), !f.downloads.isEmpty else { continue }
            jobs.append(DownloadJob(index: jobs.count, dest: dest, urls: f.downloads, sha1: f.hashes["sha1"], size: Int64(f.fileSize ?? 0)))
        }

        progress(tr("Проверка уже скачанных модов…", "Checking mods already downloaded…"), nil)
        let tracker = DownloadTracker(jobs: jobs, report: progress)
        let pending = jobs.filter { job in
            guard let sha1 = job.sha1, HTTP.fileMatches(job.dest, sha1: sha1) else { return true }
            tracker.finish(job.index)
            return false
        }
        tracker.start()

        try await withThrowingTaskGroup(of: Void.self) { group in
            var queue = pending.makeIterator()
            for _ in 0..<parallelDownloads {
                guard let job = queue.next() else { break }
                group.addTask { try await download(job, tracker: tracker) }
            }
            while try await group.next() != nil {
                if let job = queue.next() {
                    group.addTask { try await download(job, tracker: tracker) }
                }
            }
        }

        progress(tr("Копирование настроек модпака…", "Copying modpack configs…"), nil)
        for folder in ["overrides", "server-overrides"] {
            try copyTree(extracted.appendingPathComponent(folder), into: serverDir)
        }
    }

    /// Один файл: до трёх попыток по всем зеркалам из индекса, с паузой между попытками.
    private static func download(_ job: DownloadJob, tracker: DownloadTracker) async throws {
        var lastError: Error?
        for attempt in 0..<3 {
            if attempt > 0 { try await Task.sleep(for: .seconds(2 * attempt)) }
            for url in job.urls {
                try Task.checkCancellation()
                do {
                    try await HTTP.download(url, to: job.dest, sha1: job.sha1,
                                            bytes: { tracker.update(job.index, bytes: $0) })
                    tracker.finish(job.index)
                    return
                } catch {
                    if error is CancellationError { throw error }
                    lastError = error
                    tracker.update(job.index, bytes: 0)
                }
            }
        }
        throw lastError ?? AppError(tr("Не удалось скачать \(job.dest.lastPathComponent)", "Failed to download \(job.dest.lastPathComponent)"))
    }

    struct DownloadJob: Sendable {
        let index: Int
        let dest: URL
        let urls: [URL]
        let sha1: String?
        let size: Int64
    }

    /// Общий прогресс параллельной загрузки: файлы, мегабайты и скорость за последние секунды.
    final class DownloadTracker: @unchecked Sendable {
        private let lock = NSLock()
        private let sizes: [Int64]
        private let totalBytes: Int64
        private let report: @Sendable (String, Double?) -> Void
        private var received: [Int64]
        private var finished: [Bool]
        private var meter = SpeedMeter()
        private var lastReport = Date.distantPast

        init(jobs: [DownloadJob], report: @escaping @Sendable (String, Double?) -> Void) {
            sizes = jobs.map(\.size)
            totalBytes = sizes.reduce(0, +)
            received = Array(repeating: 0, count: jobs.count)
            finished = Array(repeating: false, count: jobs.count)
            self.report = report
        }

        /// Отмечает начало загрузки: уже лежавшие на диске файлы не считаются в скорость.
        func start() {
            lock.withLock { meter = SpeedMeter() }
            emit(force: true)
        }

        func update(_ i: Int, bytes: Int64) {
            lock.withLock { received[i] = bytes }
            emit(force: false)
        }

        func finish(_ i: Int) {
            lock.withLock {
                finished[i] = true
                received[i] = max(received[i], sizes[i])
            }
            emit(force: true)
        }

        private func emit(force: Bool) {
            let message: (String, Double?)? = lock.withLock {
                let now = Date()
                guard force || now.timeIntervalSince(lastReport) >= 0.3 else { return nil }
                lastReport = now
                let done = finished.filter { $0 }.count
                let got = received.reduce(0, +)
                let speed = meter.add(got, at: now) ?? 0
                let count = sizes.count
                var text = tr("Моды: \(done) из \(count)", "Mods: \(done) of \(count)")
                let fraction: Double
                if totalBytes > 0 {
                    text += " · " + tr("\(Self.mb(got)) из \(Self.mb(totalBytes)) МБ", "\(Self.mb(got)) of \(Self.mb(totalBytes)) MB")
                    fraction = min(1, Double(got) / Double(totalBytes))
                } else {
                    fraction = Double(done) / Double(max(1, count))
                }
                if speed > 0 { text += " · " + formatSpeed(speed) }
                return (text, fraction)
            }
            if let message { report(message.0, message.1) }
        }

        private static func mb(_ bytes: Int64) -> String {
            String(Int((Double(bytes) / 1_048_576).rounded()))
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
