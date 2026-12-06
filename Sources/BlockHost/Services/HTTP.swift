import Foundation
import CryptoKit

enum HTTP {
    static let userAgent = "BlockHost/\(AppInfo.version) (macOS Minecraft server manager)"

    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpAdditionalHeaders = ["User-Agent": userAgent]
        c.timeoutIntervalForRequest = 30
        // Небольшой кэш: экономим память, но иконки модов не перекачиваются постоянно.
        c.urlCache = URLCache(memoryCapacity: 2 * 1024 * 1024, diskCapacity: 50 * 1024 * 1024)
        c.requestCachePolicy = .useProtocolCachePolicy
        return URLSession(configuration: c)
    }()

    static func data(_ url: URL, headers: [String: String] = [:]) async throws -> Data {
        var req = URLRequest(url: url)
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw AppError(tr("Ошибка сети \(http.statusCode): \(url.host ?? "")", "HTTP error \(http.statusCode): \(url.host ?? "")"))
        }
        return data
    }

    static func json<T: Decodable>(_ type: T.Type, _ url: URL) async throws -> T {
        let d = try await data(url)
        do {
            return try JSONDecoder().decode(T.self, from: d)
        } catch {
            throw AppError(tr("Не удалось разобрать ответ \(url.host ?? ""): \(error.localizedDescription)",
                              "Failed to parse response from \(url.host ?? ""): \(error.localizedDescription)"))
        }
    }

    static func string(_ url: URL) async throws -> String {
        String(decoding: try await data(url), as: UTF8.self)
    }

    /// Скачивает файл с прогрессом (0...1, nil — размер неизвестен).
    static func download(_ url: URL, to dest: URL, sha1: String? = nil, sha256: String? = nil,
                         progress: (@Sendable (Double?) -> Void)? = nil) async throws {
        try Paths.ensureDir(dest.deletingLastPathComponent())
        let tmp = try await Downloader(url: url, progress: progress).run()
        defer { try? FileManager.default.removeItem(at: tmp) }
        if sha1 != nil || sha256 != nil {
            let data = try Data(contentsOf: tmp, options: .mappedIfSafe)
            if let sha1 {
                let h = Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
                if h.lowercased() != sha1.lowercased() { throw AppError(tr("Контрольная сумма не совпала: \(url.lastPathComponent)", "Checksum mismatch: \(url.lastPathComponent)")) }
            }
            if let sha256 {
                let h = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                if h.lowercased() != sha256.lowercased() { throw AppError(tr("Контрольная сумма не совпала: \(url.lastPathComponent)", "Checksum mismatch: \(url.lastPathComponent)")) }
            }
        }
        if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
        try FileManager.default.moveItem(at: tmp, to: dest)
    }
}

/// Загрузка через делегат, чтобы получать прогресс без чтения потока по байту.
final class Downloader: NSObject, URLSessionDownloadDelegate {
    private let url: URL
    private let progress: (@Sendable (Double?) -> Void)?
    private var continuation: CheckedContinuation<URL, Error>?
    private var resultURL: URL?
    private var lastReport = Date.distantPast

    init(url: URL, progress: (@Sendable (Double?) -> Void)?) {
        self.url = url
        self.progress = progress
    }

    func run() async throws -> URL {
        try Paths.ensureDir(Paths.cache)
        return try await withCheckedThrowingContinuation { cont in
            self.continuation = cont
            let config = URLSessionConfiguration.default
            config.httpAdditionalHeaders = ["User-Agent": HTTP.userAgent]
            config.urlCache = nil
            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            session.downloadTask(with: url).resume()
            session.finishTasksAndInvalidate()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let now = Date()
        guard now.timeIntervalSince(lastReport) > 0.15 else { return }
        lastReport = now
        if totalBytesExpectedToWrite > 0 {
            progress?(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
        } else {
            progress?(nil)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            return
        }
        let dest = Paths.cache.appendingPathComponent("dl-\(UUID().uuidString)")
        do {
            try FileManager.default.moveItem(at: location, to: dest)
            resultURL = dest
        } catch {
            resultURL = nil
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let cont = continuation
        continuation = nil
        if let error {
            cont?.resume(throwing: error)
        } else if let r = resultURL {
            progress?(1)
            cont?.resume(returning: r)
        } else {
            let code = (task.response as? HTTPURLResponse)?.statusCode ?? 0
            cont?.resume(throwing: AppError(tr("Не удалось скачать \(url.lastPathComponent) (код \(code))",
                                               "Failed to download \(url.lastPathComponent) (status \(code))")))
        }
    }
}
