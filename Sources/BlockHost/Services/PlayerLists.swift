import Foundation
import CryptoKit

enum PlayerListKind: String, CaseIterable, Identifiable {
    case whitelist, ops, bans, ipBans
    var id: String { rawValue }

    var file: String {
        switch self {
        case .whitelist: return "whitelist.json"
        case .ops: return "ops.json"
        case .bans: return "banned-players.json"
        case .ipBans: return "banned-ips.json"
        }
    }

    var title: String {
        switch self {
        case .whitelist: return tr("Белый список", "Whitelist")
        case .ops: return tr("Операторы", "Operators")
        case .bans: return tr("Баны", "Bans")
        case .ipBans: return tr("IP-баны", "IP bans")
        }
    }

    func addCommand(_ v: String) -> String {
        switch self {
        case .whitelist: return "whitelist add \(v)"
        case .ops: return "op \(v)"
        case .bans: return "ban \(v)"
        case .ipBans: return "ban-ip \(v)"
        }
    }

    func removeCommand(_ v: String) -> String {
        switch self {
        case .whitelist: return "whitelist remove \(v)"
        case .ops: return "deop \(v)"
        case .bans: return "pardon \(v)"
        case .ipBans: return "pardon-ip \(v)"
        }
    }
}

struct PlayerEntry: Identifiable, Hashable {
    var name: String
    var uuid: String?
    var ip: String?
    var reason: String?
    var level: Int?
    var id: String { (ip ?? name) + (uuid ?? "") }
    var display: String { ip ?? name }
}

/// Работа с whitelist.json / ops.json / banned-*.json, когда сервер остановлен.
enum PlayerLists {
    static func load(_ kind: PlayerListKind, dir: URL) -> [PlayerEntry] {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(kind.file)),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.map {
            PlayerEntry(name: $0["name"] as? String ?? "", uuid: $0["uuid"] as? String, ip: $0["ip"] as? String,
                        reason: $0["reason"] as? String, level: $0["level"] as? Int)
        }
    }

    static func add(_ kind: PlayerListKind, value: String, dir: URL, onlineMode: Bool) async throws {
        let url = dir.appendingPathComponent(kind.file)
        var arr = ((try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [[String: Any]]) ?? []
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        df.locale = Locale(identifier: "en_US_POSIX")
        let now = df.string(from: Date())

        if kind == .ipBans {
            guard !arr.contains(where: { ($0["ip"] as? String) == value }) else { return }
            arr.append(["ip": value, "created": now, "source": "BlockHost", "expires": "forever", "reason": "Banned by an operator."])
        } else {
            let (uuid, name) = try await resolve(value, onlineMode: onlineMode)
            guard !arr.contains(where: { ($0["uuid"] as? String) == uuid }) else { return }
            switch kind {
            case .whitelist: arr.append(["uuid": uuid, "name": name])
            case .ops: arr.append(["uuid": uuid, "name": name, "level": 4, "bypassesPlayerLimit": false])
            case .bans: arr.append(["uuid": uuid, "name": name, "created": now, "source": "BlockHost", "expires": "forever", "reason": "Banned by an operator."])
            case .ipBans: break
            }
        }
        try write(arr, to: url)
    }

    static func remove(_ kind: PlayerListKind, entry: PlayerEntry, dir: URL) throws {
        let url = dir.appendingPathComponent(kind.file)
        var arr = ((try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [[String: Any]]) ?? []
        arr.removeAll {
            if let ip = entry.ip { return ($0["ip"] as? String) == ip }
            if let u = entry.uuid, let x = $0["uuid"] as? String { return x == u }
            return ($0["name"] as? String)?.lowercased() == entry.name.lowercased()
        }
        try write(arr, to: url)
    }

    private static func write(_ arr: [[String: Any]], to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: arr, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: url, options: .atomic)
    }

    /// UUID игрока: лицензия — через API Mojang, пиратский режим — offline UUID как у сервера.
    static func resolve(_ name: String, onlineMode: Bool) async throws -> (String, String) {
        if onlineMode {
            struct P: Decodable { let id: String; let name: String }
            let url = URL(string: "https://api.mojang.com/users/profiles/minecraft/\(name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name)")!
            guard let p = try? await HTTP.json(P.self, url) else {
                throw AppError(tr("Игрок «\(name)» не найден среди лицензионных аккаунтов.", "Player \"\(name)\" not found among Minecraft accounts."))
            }
            return (dashed(p.id), p.name)
        }
        return (offlineUUID(name), name)
    }

    static func dashed(_ hex: String) -> String {
        guard hex.count == 32 else { return hex }
        let c = Array(hex)
        return [String(c[0..<8]), String(c[8..<12]), String(c[12..<16]), String(c[16..<20]), String(c[20..<32])].joined(separator: "-")
    }

    /// Как Java UUID.nameUUIDFromBytes("OfflinePlayer:" + name).
    static func offlineUUID(_ name: String) -> String {
        var bytes = Array(Insecure.MD5.hash(data: Data("OfflinePlayer:\(name)".utf8)))
        bytes[6] = (bytes[6] & 0x0f) | 0x30
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        return dashed(bytes.map { String(format: "%02x", $0) }.joined())
    }
}
