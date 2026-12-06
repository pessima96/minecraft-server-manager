import Foundation

/// Чтение/запись server.properties с сохранением порядка и комментариев.
struct PropertiesFile {
    private enum Line {
        case comment(String)
        case pair(String, String)
    }

    private var lines: [Line] = []

    init() {}

    init(url: URL) {
        self.init(text: (try? String(contentsOf: url, encoding: .utf8)) ?? "")
    }

    init(text: String) {
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("!") {
                if !trimmed.isEmpty { lines.append(.comment(line)) }
                continue
            }
            if let eq = line.firstIndex(of: "=") {
                let k = String(line[..<eq]).trimmingCharacters(in: .whitespaces)
                let v = Self.unescape(String(line[line.index(after: eq)...]))
                lines.append(.pair(k, v))
            } else {
                lines.append(.pair(trimmed, ""))
            }
        }
    }

    var keys: [String] {
        lines.compactMap { if case let .pair(k, _) = $0 { return k } else { return nil } }
    }

    var dictionary: [String: String] {
        var d: [String: String] = [:]
        for l in lines { if case let .pair(k, v) = l { d[k] = v } }
        return d
    }

    subscript(key: String) -> String? {
        get {
            for l in lines { if case let .pair(k, v) = l, k == key { return v } }
            return nil
        }
        set {
            if let i = lines.firstIndex(where: { if case let .pair(k, _) = $0 { return k == key } else { return false } }) {
                if let newValue { lines[i] = .pair(key, newValue) } else { lines.remove(at: i) }
            } else if let newValue {
                lines.append(.pair(key, newValue))
            }
        }
    }

    func text() -> String {
        var out = ""
        var hasHeader = false
        for l in lines {
            switch l {
            case .comment(let c):
                out += c + "\n"
                hasHeader = true
            case .pair(let k, let v):
                out += "\(k)=\(Self.escape(v))\n"
            }
        }
        if !hasHeader { out = "#Minecraft server properties\n#Edited by BlockHost\n" + out }
        return out
    }

    func save(to url: URL) throws {
        try text().write(to: url, atomically: true, encoding: .utf8)
    }

    // Java Properties: экранирование не-ASCII через \uXXXX (сервер читает в ISO-8859-1 в старых версиях).
    private static func escape(_ s: String) -> String {
        var out = ""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "=": out += "\\="
            case ":": out += "\\:"
            default:
                if scalar.value > 0x7E || scalar.value < 0x20 {
                    for unit in String(scalar).utf16 { out += String(format: "\\u%04X", unit) }
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out
    }

    private static func unescape(_ s: String) -> String {
        guard s.contains("\\") else { return s }
        var out = ""
        var utf16: [UInt16] = []
        var it = Array(s.unicodeScalars)[...]
        func flush() {
            if !utf16.isEmpty { out += String(decoding: utf16, as: UTF16.self); utf16.removeAll() }
        }
        while let c = it.popFirst() {
            if c == "\\", let n = it.popFirst() {
                switch n {
                case "u":
                    let hex = String(String.UnicodeScalarView(it.prefix(4)))
                    if hex.count == 4, let v = UInt16(hex, radix: 16) {
                        utf16.append(v)
                        it = it.dropFirst(4)
                        continue
                    }
                    flush(); out += "u"
                case "n": flush(); out += "\n"
                case "t": flush(); out += "\t"
                default: flush(); out.unicodeScalars.append(n)
                }
            } else {
                flush()
                out.unicodeScalars.append(c)
            }
        }
        flush()
        return out
    }
}
