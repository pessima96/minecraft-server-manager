import Foundation

enum Paths {
    static let fm = FileManager.default

    static var appSupport: URL {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("BlockHost", isDirectory: true)
    }

    static var javaRoot: URL { appSupport.appendingPathComponent("Java", isDirectory: true) }
    static var defaultServersRoot: URL { appSupport.appendingPathComponent("Servers", isDirectory: true) }

    static var cache: URL {
        let base = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("BlockHost", isDirectory: true)
    }

    static func ensureDir(_ url: URL) throws {
        if !fm.fileExists(atPath: url.path) {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    /// Новый уникальный временный каталог в кэше.
    static func makeTempDir(_ prefix: String = "tmp") throws -> URL {
        let dir = cache.appendingPathComponent("\(prefix)-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try ensureDir(dir)
        return dir
    }

    /// Безопасное имя папки из произвольного названия.
    static func folderName(for name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        var s = String(name.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
        s = s.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { s = "server" }
        return String(s.prefix(48))
    }

    /// Проверяет, что relative путь не выходит за пределы base (защита от ../ в архивах).
    static func safeJoin(_ base: URL, _ relative: String) -> URL? {
        let cleaned = relative.replacingOccurrences(of: "\\", with: "/")
        if cleaned.hasPrefix("/") { return nil }
        // .standardized убирает «.» и «..» только по строке. standardizedFileURL смотрит на диск и срезает
        // «/private» лишь у существующих путей — тогда ещё не скачанный файл под /private/tmp не проходил проверку.
        let target = base.appendingPathComponent(cleaned).standardized
        let basePath = base.standardized.path
        guard target.path == basePath || target.path.hasPrefix(basePath + "/") else { return nil }
        return target
    }

    static func directorySize(_ url: URL) -> Int64 {
        guard let e = fm.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey], options: [], errorHandler: nil) else { return 0 }
        var total: Int64 = 0
        for case let f as URL in e {
            if let v = try? f.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey]), v.isRegularFile == true {
                total += Int64(v.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }
}

func formatBytes(_ bytes: Int64) -> String {
    let f = ByteCountFormatter()
    f.countStyle = .file
    return f.string(fromByteCount: bytes)
}

/// Скорость загрузки: «1,4 МБ/с» / «1.4 MB/s», меньше мегабайта — в КБ/с.
func formatSpeed(_ bytesPerSecond: Double) -> String {
    let mbps = bytesPerSecond / 1_048_576
    if mbps >= 1 {
        let s = String(format: "%.1f", mbps)
        return tr(s.replacingOccurrences(of: ".", with: ",") + " МБ/с", s + " MB/s")
    }
    let kb = Int((bytesPerSecond / 1024).rounded())
    return tr("\(kb) КБ/с", "\(kb) KB/s")
}

func formatMB(_ mb: Int) -> String {
    if mb >= 1024 {
        let gb = Double(mb) / 1024
        return gb.truncatingRemainder(dividingBy: 1) == 0 ? String(format: "%.0f GB", gb) : String(format: "%.1f GB", gb)
    }
    return "\(mb) MB"
}

func formatDuration(_ seconds: TimeInterval) -> String {
    let s = Int(seconds)
    let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    if h > 0 { return String(format: "%d:%02d:%02d", h, m, sec) }
    return String(format: "%d:%02d", m, sec)
}

enum AppInfo {
    /// Версия из Info.plist; при запуске без .app (swift run) — запасное значение.
    static let version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
}

/// Занятая память Mac по счётчикам ядра: память приложений + связанная + сжатая (как в «Мониторинге системы»).
enum SystemMemory {
    static func usedBytes() -> UInt64? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let pages = UInt64(stats.internal_page_count) - UInt64(min(stats.purgeable_count, stats.internal_page_count))
            + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        return pages * UInt64(vm_kernel_page_size)
    }
}
