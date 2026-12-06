import Foundation
import Observation
import Darwin

enum ServerState: Equatable {
    case stopped
    case installing
    case installFailed(String)
    case starting
    case running
    case stopping
    case crashed(Int32)

    var isActive: Bool { self == .starting || self == .running || self == .stopping }
    var canStart: Bool {
        switch self {
        case .stopped, .crashed: return true
        default: return false
        }
    }
}

struct ConsoleLine {
    enum Level { case info, warn, error, command, system }
    let text: String
    let level: Level

    static func classify(_ s: String) -> Level {
        if s.contains("WARN]") || s.contains("/WARN") || s.contains("[WARNING]") { return .warn }
        if s.contains("ERROR]") || s.contains("/ERROR") || s.contains("FATAL]") || s.contains("Exception") || s.hasPrefix("\tat ") { return .error }
        return .info
    }
}

/// Кольцевой буфер консоли — ограничивает память при болтливых серверах.
struct ConsoleBuffer {
    let cap: Int
    private(set) var lines: [ConsoleLine] = []
    init(cap: Int) { self.cap = cap; lines.reserveCapacity(min(cap, 512)) }
    mutating func append(contentsOf new: [ConsoleLine]) {
        lines.append(contentsOf: new)
        if lines.count > cap { lines.removeFirst(lines.count - cap) }
    }
    mutating func clear() { lines.removeAll(keepingCapacity: false) }
}

/// Работающий (или нет) сервер: процесс Java, консоль, игроки, статистика.
@MainActor
@Observable
final class ServerRuntime: Identifiable {
    let id: UUID
    var config: ServerConfig
    private(set) var dir: URL

    var state: ServerState = .stopped
    var installStep = ""
    var installProgress: Double?
    var onlinePlayers: [String] = []
    var startedAt: Date?
    var cpuHistory: [Double] = []
    var memHistory: [Double] = []
    var cpuNow: Double = 0
    var memNowMB: Double = 0
    var hint: String?
    var needsEULA = false
    var backupInProgress = false
    var consoleRevision = 0

    @ObservationIgnored private(set) var console = ConsoleBuffer(cap: 3000)
    @ObservationIgnored private var listeners: [UUID: ([ConsoleLine]) -> Void] = [:]
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var stdinHandle: FileHandle?
    @ObservationIgnored private var sink: LineSink?
    @ObservationIgnored private var userStopped = false
    @ObservationIgnored private var restartAfterStop = false
    @ObservationIgnored private var crashTimes: [Date] = []
    @ObservationIgnored private var statsTimer: Timer?
    @ObservationIgnored private var backupTimer: Timer?
    @ObservationIgnored private var lastSample: ProcessStats.Sample?
    @ObservationIgnored private var sawSave = false
    @ObservationIgnored var onStateChange: (() -> Void)?

    init(config: ServerConfig, dir: URL) {
        self.id = config.id
        self.config = config
        self.dir = dir
    }

    var pid: pid_t? { process?.isRunning == true ? process?.processIdentifier : nil }

    /// Кэш server.properties, чтобы не читать файл при каждой перерисовке.
    @ObservationIgnored private var propsCache: PropertiesFile?
    var propsRevision = 0

    var properties: PropertiesFile {
        _ = propsRevision
        if let propsCache { return propsCache }
        let p = PropertiesFile(url: dir.appendingPathComponent("server.properties"))
        propsCache = p
        return p
    }

    func reloadProperties() {
        propsCache = nil
        propsRevision &+= 1
    }

    func saveProperties(_ p: PropertiesFile) throws {
        try p.save(to: dir.appendingPathComponent("server.properties"))
        reloadProperties()
    }

    var port: Int { Int(properties["server-port"] ?? "") ?? 25565 }
    var maxPlayers: Int { Int(properties["max-players"] ?? "") ?? 20 }
    var levelName: String {
        let n = properties["level-name"] ?? "world"
        return n.isEmpty ? "world" : n
    }

    func saveConfig() {
        try? config.save(to: dir)
    }

    // MARK: - Консоль

    func addListener(_ f: @escaping ([ConsoleLine]) -> Void) -> UUID {
        let id = UUID()
        listeners[id] = f
        return id
    }

    func removeListener(_ id: UUID) { listeners[id] = nil }

    func appendSystem(_ text: String) {
        deliver([ConsoleLine(text: "[BlockHost] " + text, level: .system)])
    }

    func appendInstallLog(_ text: String) {
        deliver([ConsoleLine(text: text, level: ConsoleLine.classify(text))])
    }

    func clearConsole() {
        console.clear()
        consoleRevision += 1
        listeners.values.forEach { $0([]) }
    }

    private func deliver(_ lines: [ConsoleLine]) {
        guard !lines.isEmpty else { return }
        console.append(contentsOf: lines)
        consoleRevision &+= 1
        for l in listeners.values { l(lines) }
    }

    private func receive(_ raw: [String]) {
        var out: [ConsoleLine] = []
        out.reserveCapacity(raw.count)
        for s in raw {
            parse(s)
            out.append(ConsoleLine(text: s, level: ConsoleLine.classify(s)))
        }
        deliver(out)
    }

    private static let joinRx = try! NSRegularExpression(pattern: #"\]: \.?([A-Za-z0-9_\.]{1,32})(?:\[[^\]]*\])? joined the game"#)
    private static let leftRx = try! NSRegularExpression(pattern: #"\]: \.?([A-Za-z0-9_\.]{1,32}) left the game"#)
    private static let listRx = try! NSRegularExpression(pattern: #"There are \d+ (?:of a max of|/) ?\d+ players online:(.*)$"#)

    private func firstGroup(_ rx: NSRegularExpression, _ s: String) -> String? {
        guard let m = rx.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }

    private func parse(_ s: String) {
        if state == .starting, s.contains("Done ("), s.contains(")!") {
            state = .running
            hint = nil
            reloadProperties()
            onStateChange?()
            send("list", echo: false)
        }
        if s.contains(" joined the game"), let n = firstGroup(Self.joinRx, s), !onlinePlayers.contains(n) {
            onlinePlayers.append(n)
        } else if s.contains(" left the game"), let n = firstGroup(Self.leftRx, s) {
            onlinePlayers.removeAll { $0 == n }
        } else if s.contains("players online:"), let list = firstGroup(Self.listRx, s) {
            onlinePlayers = list.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        if s.contains("Saved the game") || s.contains("ThreadedAnvilChunkStorage: All dimensions are saved") || s.contains("All dimensions are saved") {
            sawSave = true
        }
        if s.contains("FAILED TO BIND TO PORT") || s.contains("Address already in use") {
            hint = tr("Порт \(port) уже занят другим приложением или сервером. Смените порт в настройках.",
                      "Port \(port) is already in use. Change the port in settings.")
        }
        if s.contains("You need to agree to the EULA") {
            needsEULA = true
        }
        if s.contains("UnsupportedClassVersionError") {
            hint = tr("Версия Java не подходит этому серверу. Выберите другую Java в настройках сервера.",
                      "Java version doesn't match this server. Pick another Java in server settings.")
        }
    }

    // MARK: - Запуск/остановка

    func buildArguments() -> [String] {
        var a: [String] = []
        let maxMB = max(512, config.maxMemoryMB)
        let minMB = min(max(256, config.minMemoryMB), maxMB)
        a.append("-Xms\(minMB)M")
        a.append("-Xmx\(maxMB)M")
        if config.optimizedFlags {
            a += ["-XX:+UseG1GC", "-XX:+ParallelRefProcEnabled", "-XX:MaxGCPauseMillis=200",
                  "-XX:+UnlockExperimentalVMOptions", "-XX:+DisableExplicitGC",
                  "-XX:G1NewSizePercent=30", "-XX:G1MaxNewSizePercent=40", "-XX:G1HeapRegionSize=8M",
                  "-XX:G1ReservePercent=20", "-XX:G1HeapWastePercent=5", "-XX:G1MixedGCCountTarget=4",
                  "-XX:InitiatingHeapOccupancyPercent=15", "-XX:G1MixedGCLiveThresholdPercent=90",
                  "-XX:G1RSetUpdatingPauseTimePercent=5", "-XX:SurvivorRatio=32",
                  "-XX:+PerfDisableSharedMem", "-XX:MaxTenuringThreshold=1"]
            if config.javaMajor >= 25 { a.append("-XX:+UseCompactObjectHeaders") }
        }
        a.append("-Dfile.encoding=UTF-8")
        a += config.extraJVMArgs.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
        a += config.launchArgs
        a.append("nogui")
        return a
    }

    func start() async {
        guard state.canStart, config.installed else { return }
        hint = nil
        needsEULA = false
        if !ServerInstaller.eulaAccepted(dir: dir) {
            needsEULA = true
            return
        }
        if !NetworkInfo.isPortFree(port) {
            hint = tr("Порт \(port) уже занят. Возможно, запущен другой сервер. Смените порт в настройках.",
                      "Port \(port) is already in use. Another server may be running. Change the port in settings.")
            return
        }
        state = .starting
        onStateChange?()
        userStopped = false
        restartAfterStop = false
        onlinePlayers = []

        let java: URL
        do {
            java = try await JavaManager.shared.ensure(config.javaMajor) { [weak self] step, _ in
                Task { @MainActor in self?.installStep = step }
            }
        } catch {
            appendSystem(tr("Не удалось подготовить Java: ", "Failed to prepare Java: ") + error.localizedDescription)
            state = .crashed(-1)
            onStateChange?()
            return
        }

        let p = Process()
        p.executableURL = java
        p.arguments = buildArguments()
        p.currentDirectoryURL = dir
        var env = ProcessInfo.processInfo.environment
        env["JAVA_HOME"] = java.deletingLastPathComponent().deletingLastPathComponent().path
        p.environment = env

        let out = Pipe()
        let inp = Pipe()
        p.standardOutput = out
        p.standardError = out
        p.standardInput = inp

        let sink = LineSink { [weak self] lines in self?.receive(lines) }
        self.sink = sink
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { sink.feed(d) }
        }
        p.terminationHandler = { [weak self] proc in
            let code = proc.terminationStatus
            out.fileHandleForReading.readabilityHandler = nil
            if let rest = try? out.fileHandleForReading.readToEnd(), !rest.isEmpty { sink.feed(rest) }
            sink.finish()
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.handleExit(code) }
            }
        }

        appendSystem(tr("Запуск: ", "Starting: ") + "java " + p.arguments!.joined(separator: " "))
        do {
            try p.run()
        } catch {
            appendSystem(tr("Не удалось запустить Java: ", "Failed to launch Java: ") + error.localizedDescription)
            state = .crashed(-1)
            onStateChange?()
            return
        }
        process = p
        stdinHandle = inp.fileHandleForWriting
        startedAt = Date()
        cpuHistory = []
        memHistory = []
        lastSample = nil
        startStats()
        scheduleBackups()
        if config.upnpOnStart {
            let port = self.port
            Task { [weak self] in
                let r = await UPnP.shared.openPort(port)
                self?.appendSystem(r.message)
            }
        }
    }

    private func handleExit(_ code: Int32) {
        sink = nil
        process = nil
        stdinHandle = nil
        stopStats()
        backupTimer?.invalidate()
        backupTimer = nil
        startedAt = nil
        onlinePlayers = []
        cpuNow = 0
        memNowMB = 0
        reloadProperties()

        if restartAfterStop {
            restartAfterStop = false
            state = .stopped
            appendSystem(tr("Сервер остановлен, перезапуск…", "Server stopped, restarting…"))
            Task { await start() }
            return
        }
        if userStopped || code == 0 || code == 130 || code == 143 {
            state = .stopped
            appendSystem(tr("Сервер остановлен.", "Server stopped.") + (code != 0 ? " (code \(code))" : ""))
        } else {
            state = .crashed(code)
            appendSystem(tr("Сервер завершился с ошибкой (код \(code)).", "Server exited with error (code \(code))."))
            if config.autoRestart && !needsEULA && hint == nil {
                let now = Date()
                crashTimes = crashTimes.filter { now.timeIntervalSince($0) < 600 } + [now]
                if crashTimes.count <= 3 {
                    appendSystem(tr("Автоперезапуск через 5 секунд…", "Auto-restart in 5 seconds…"))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                        MainActor.assumeIsolated {
                            guard let self, case .crashed = self.state else { return }
                            Task { await self.start() }
                        }
                    }
                } else {
                    appendSystem(tr("Сервер падает слишком часто — автоперезапуск отключён до ручного запуска.",
                                    "Server crashes too often — auto-restart paused until manual start."))
                    crashTimes = []
                }
            }
        }
        onStateChange?()
    }

    func stop() {
        guard let p = process, p.isRunning else { return }
        userStopped = true
        state = .stopping
        onStateChange?()
        send("stop", echo: true)
        let pid = p.processIdentifier
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self, weak p] in
            guard let p, p.isRunning, p.processIdentifier == pid else { return }
            MainActor.assumeIsolated { self?.appendSystem(tr("Сервер не остановился за 60 секунд — завершаем принудительно.", "Server didn't stop in 60s — terminating.")) }
            p.terminate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak p] in
                if let p, p.isRunning { Darwin.kill(p.processIdentifier, SIGKILL) }
            }
        }
    }

    func restart() {
        guard process?.isRunning == true else {
            Task { await start() }
            return
        }
        restartAfterStop = true
        stop()
    }

    func forceKill() {
        guard let p = process, p.isRunning else { return }
        userStopped = true
        appendSystem(tr("Принудительное завершение процесса.", "Force killing the process."))
        Darwin.kill(p.processIdentifier, SIGKILL)
    }

    func send(_ command: String, echo: Bool = true) {
        guard let h = stdinHandle else { return }
        var c = command.trimmingCharacters(in: .whitespacesAndNewlines)
        if c.hasPrefix("/") { c.removeFirst() }
        guard !c.isEmpty else { return }
        do {
            try h.write(contentsOf: Data((c + "\n").utf8))
            if echo { deliver([ConsoleLine(text: "> " + c, level: .command)]) }
        } catch {
            appendSystem(tr("Не удалось отправить команду.", "Failed to send command."))
        }
    }

    /// Ждёт, пока сервер сохранит мир (для бэкапов «на лету»).
    func saveWorldAndWait() async {
        guard state == .running else { return }
        sawSave = false
        send("save-all flush", echo: false)
        for _ in 0..<80 {
            if sawSave { break }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }

    // MARK: - Статистика

    private func startStats() {
        stopStats()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickStats() }
        }
        RunLoop.main.add(t, forMode: .common)
        statsTimer = t
    }

    private func stopStats() {
        statsTimer?.invalidate()
        statsTimer = nil
    }

    private func tickStats() {
        guard let pid, let s = ProcessStats.sample(pid: pid) else { return }
        if let last = lastSample {
            cpuNow = ProcessStats.cpuPercent(from: last, to: s)
            cpuHistory.append(cpuNow)
            if cpuHistory.count > 90 { cpuHistory.removeFirst(cpuHistory.count - 90) }
        }
        lastSample = s
        memNowMB = Double(s.footprintBytes) / 1024 / 1024
        memHistory.append(memNowMB)
        if memHistory.count > 90 { memHistory.removeFirst(memHistory.count - 90) }
    }

    // MARK: - Бэкапы по расписанию

    func scheduleBackups() {
        backupTimer?.invalidate()
        backupTimer = nil
        guard config.backupEnabled, process != nil else { return }
        let interval = TimeInterval(max(1, config.backupIntervalHours)) * 3600
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.createBackup(automatic: true) }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        backupTimer = t
    }

    @discardableResult
    func createBackup(automatic: Bool = false) async -> Bool {
        guard !backupInProgress else { return false }
        backupInProgress = true
        defer { backupInProgress = false }
        let live = state == .running
        if live {
            send("save-off", echo: false)
            await saveWorldAndWait()
        }
        defer { if live && state == .running { send("save-on", echo: false) } }
        do {
            let url = try await BackupManager.create(serverDir: dir, levelName: levelName, includeAll: config.backupIncludeAll)
            appendSystem(tr("Бэкап создан: ", "Backup created: ") + url.lastPathComponent)
            if automatic { BackupManager.prune(serverDir: dir, keep: config.backupKeep) }
            return true
        } catch {
            appendSystem(tr("Ошибка бэкапа: ", "Backup failed: ") + error.localizedDescription)
            return false
        }
    }

    func relocate(to newDir: URL) { dir = newDir }
}

/// Собирает вывод процесса в строки и отдаёт их на главный поток пачками (не чаще ~12 раз/сек).
final class LineSink: @unchecked Sendable {
    private let lock = NSLock()
    private var partial = Data()
    private var lines: [String] = []
    private var scheduled = false
    private let handler: @MainActor ([String]) -> Void
    private static let ansi = try! NSRegularExpression(pattern: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]")

    init(handler: @escaping @MainActor ([String]) -> Void) { self.handler = handler }

    func feed(_ d: Data) {
        lock.lock()
        partial.append(d)
        while let idx = partial.firstIndex(of: 0x0A) {
            let ld = partial[partial.startIndex..<idx]
            partial.removeSubrange(partial.startIndex...idx)
            lines.append(Self.clean(String(decoding: ld, as: UTF8.self)))
        }
        // Защита от бесконечной строки без перевода строки.
        if partial.count > 64_000 {
            lines.append(Self.clean(String(decoding: partial, as: UTF8.self)))
            partial.removeAll()
        }
        let schedule = !scheduled && !lines.isEmpty
        if schedule { scheduled = true }
        lock.unlock()
        if schedule {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.drain() }
        }
    }

    func finish() {
        lock.lock()
        if !partial.isEmpty {
            lines.append(Self.clean(String(decoding: partial, as: UTF8.self)))
            partial.removeAll()
        }
        lock.unlock()
        DispatchQueue.main.async { [weak self] in self?.drain() }
    }

    private func drain() {
        lock.lock()
        let batch = lines
        lines.removeAll()
        scheduled = false
        lock.unlock()
        guard !batch.isEmpty else { return }
        MainActor.assumeIsolated { handler(batch) }
    }

    private static func clean(_ s: String) -> String {
        var t = s
        if t.hasSuffix("\r") { t.removeLast() }
        if t.contains("\u{1B}") {
            t = ansi.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "")
        }
        if t.hasPrefix(">") { t = String(t.drop(while: { $0 == ">" || $0 == " " })) }
        return t
    }
}
