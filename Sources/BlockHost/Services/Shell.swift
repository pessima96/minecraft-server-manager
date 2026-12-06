import Foundation

/// Запуск внешних утилит (tar, ditto, zip, java-инсталлеры) без блокировки UI.
enum Shell {
    struct Result {
        let status: Int32
        let output: String
    }

    @discardableResult
    static func run(_ executable: String, _ args: [String], cwd: URL? = nil,
                    onLine: (@Sendable (String) -> Void)? = nil) async throws -> Result {
        try await withCheckedThrowingContinuation { cont in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: executable)
            p.arguments = args
            if let cwd { p.currentDirectoryURL = cwd }
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            p.standardInput = FileHandle.nullDevice

            let collector = OutputCollector(onLine: onLine)
            pipe.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                if !d.isEmpty { collector.append(d) }
            }
            p.terminationHandler = { proc in
                pipe.fileHandleForReading.readabilityHandler = nil
                let rest = (try? pipe.fileHandleForReading.readToEnd()) ?? nil
                if let rest, !rest.isEmpty { collector.append(rest) }
                collector.finish()
                cont.resume(returning: Result(status: proc.terminationStatus, output: collector.text))
            }
            do {
                try p.run()
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                cont.resume(throwing: error)
            }
        }
    }

    /// То же, но бросает ошибку при ненулевом коде выхода.
    @discardableResult
    static func check(_ executable: String, _ args: [String], cwd: URL? = nil,
                      onLine: (@Sendable (String) -> Void)? = nil) async throws -> String {
        let r = try await run(executable, args, cwd: cwd, onLine: onLine)
        guard r.status == 0 else {
            let tail = r.output.split(separator: "\n").suffix(6).joined(separator: "\n")
            throw AppError("\((executable as NSString).lastPathComponent) exit \(r.status)\n\(tail)")
        }
        return r.output
    }
}

private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private var all = ""
    private let onLine: (@Sendable (String) -> Void)?
    private let maxStored = 200_000

    init(onLine: (@Sendable (String) -> Void)?) { self.onLine = onLine }

    func append(_ d: Data) {
        lock.lock()
        buffer.append(d)
        var lines: [String] = []
        while let idx = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[buffer.startIndex..<idx]
            buffer.removeSubrange(buffer.startIndex...idx)
            lines.append(String(decoding: lineData, as: UTF8.self).trimmingCharacters(in: .init(charactersIn: "\r")))
        }
        for l in lines where all.count < maxStored { all += l + "\n" }
        lock.unlock()
        if let onLine { lines.forEach(onLine) }
    }

    func finish() {
        lock.lock()
        let rest = buffer.isEmpty ? nil : String(decoding: buffer, as: UTF8.self)
        buffer.removeAll()
        if let rest { all += rest }
        lock.unlock()
        if let rest, let onLine { onLine(rest) }
    }

    var text: String {
        lock.lock(); defer { lock.unlock() }
        return all
    }
}
