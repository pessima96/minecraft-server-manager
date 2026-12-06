import Foundation
import Darwin

enum NetworkInfo {
    /// Локальный IPv4 (Wi‑Fi/Ethernet), по которому к серверу подключаются из домашней сети.
    static func localIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var candidates: [(String, String)] = []
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let flags = Int32(p.pointee.ifa_flags)
            if let addr = p.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
               (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 {
                let name = String(cString: p.pointee.ifa_name)
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    if !ip.hasPrefix("169.254") { candidates.append((name, ip)) }
                }
            }
            ptr = p.pointee.ifa_next
        }
        let preferred = candidates.first { $0.0 == "en0" } ?? candidates.first { $0.0.hasPrefix("en") } ?? candidates.first
        return preferred?.1
    }

    /// Свободен ли TCP-порт (пробуем занять его так же, как это делает Java).
    static func isPortFree(_ port: Int) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return true }
        defer { close(fd) }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(port).bigEndian)
        addr.sin_addr = in_addr(s_addr: INADDR_ANY)
        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        return r == 0
    }

    static func publicIP() async -> String? {
        guard let s = try? await HTTP.string(URL(string: "https://api.ipify.org")!) else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    /// Частный или CGNAT-адрес (значит, провайдер не даёт «белый» IP).
    static func isPrivateOrCGNAT(_ ip: String) -> Bool {
        let p = ip.split(separator: ".").compactMap { Int($0) }
        guard p.count == 4 else { return false }
        if p[0] == 10 { return true }
        if p[0] == 172 && (16...31).contains(p[1]) { return true }
        if p[0] == 192 && p[1] == 168 { return true }
        if p[0] == 100 && (64...127).contains(p[1]) { return true }
        return false
    }
}

/// Автоматический проброс порта на роутере через UPnP IGD.
actor UPnP {
    static let shared = UPnP()

    struct Result {
        let ok: Bool
        let message: String
        var externalIP: String? = nil
    }

    private var gateway: (control: URL, service: String)?

    private func discover() async throws -> (URL, String) {
        if let gateway { return gateway }
        let locations = await Task.detached { Self.ssdpSearch() }.value
        guard !locations.isEmpty else {
            throw AppError(tr("Роутер с UPnP не найден. Включите UPnP в настройках роутера или пробросьте порт вручную.",
                              "No UPnP router found. Enable UPnP on your router or forward the port manually."))
        }
        for loc in locations {
            guard let xml = try? await HTTP.string(loc) else { continue }
            if let found = Self.findService(xml: xml, location: loc) {
                gateway = found
                return found
            }
        }
        throw AppError(tr("Роутер найден, но не поддерживает проброс портов по UPnP.", "Router found but doesn't support UPnP port mapping."))
    }

    func openPort(_ port: Int) async -> Result {
        do {
            let (control, service) = try await discover()
            guard let local = NetworkInfo.localIPv4() else { return Result(ok: false, message: tr("Нет подключения к сети.", "No network connection.")) }
            let body = """
            <NewRemoteHost></NewRemoteHost><NewExternalPort>\(port)</NewExternalPort><NewProtocol>TCP</NewProtocol>\
            <NewInternalPort>\(port)</NewInternalPort><NewInternalClient>\(local)</NewInternalClient><NewEnabled>1</NewEnabled>\
            <NewPortMappingDescription>BlockHost Minecraft</NewPortMappingDescription><NewLeaseDuration>0</NewLeaseDuration>
            """
            _ = try await soap(control, service, "AddPortMapping", body)
            let ext = try? await externalIP()
            var msg = tr("Порт \(port) открыт на роутере (UPnP).", "Port \(port) opened on the router (UPnP).")
            if let ext, NetworkInfo.isPrivateOrCGNAT(ext) {
                msg += " " + tr("Но внешний адрес роутера (\(ext)) — серый: провайдер использует NAT, друзья извне не подключатся. Нужен туннель (playit.gg, Radmin VPN, ZeroTier) или белый IP.",
                               "But the router's WAN address (\(ext)) is private: your ISP uses CGNAT, so friends can't connect directly. Use a tunnel (playit.gg, ZeroTier) or get a public IP.")
            }
            return Result(ok: true, message: msg, externalIP: ext)
        } catch {
            return Result(ok: false, message: error.localizedDescription)
        }
    }

    func closePort(_ port: Int) async -> Result {
        do {
            let (control, service) = try await discover()
            let body = "<NewRemoteHost></NewRemoteHost><NewExternalPort>\(port)</NewExternalPort><NewProtocol>TCP</NewProtocol>"
            _ = try await soap(control, service, "DeletePortMapping", body)
            return Result(ok: true, message: tr("Проброс порта \(port) удалён.", "Port \(port) mapping removed."))
        } catch {
            return Result(ok: false, message: error.localizedDescription)
        }
    }

    func externalIP() async throws -> String? {
        let (control, service) = try await discover()
        let resp = try await soap(control, service, "GetExternalIPAddress", "")
        return Self.tag("NewExternalIPAddress", in: resp)
    }

    private func soap(_ url: URL, _ service: String, _ action: String, _ args: String) async throws -> String {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 6
        req.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        req.setValue("\"\(service)#\(action)\"", forHTTPHeaderField: "SOAPAction")
        req.httpBody = Data("""
        <?xml version="1.0"?>
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">\
        <s:Body><u:\(action) xmlns:u="\(service)">\(args)</u:\(action)></s:Body></s:Envelope>
        """.utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let text = String(decoding: data, as: UTF8.self)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            let desc = Self.tag("errorDescription", in: text) ?? "HTTP \(http.statusCode)"
            throw AppError(tr("Роутер отклонил запрос: \(desc)", "Router rejected request: \(desc)"))
        }
        return text
    }

    private static func tag(_ name: String, in xml: String) -> String? {
        guard let s = xml.range(of: "<\(name)>"), let e = xml.range(of: "</\(name)>", range: s.upperBound..<xml.endIndex) else { return nil }
        return String(xml[s.upperBound..<e.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func findService(xml: String, location: URL) -> (URL, String)? {
        let base = tag("URLBase", in: xml).flatMap(URL.init(string:)) ?? location
        var rest = xml[...]
        var found: [(URL, String)] = []
        while let s = rest.range(of: "<service>"), let e = rest.range(of: "</service>", range: s.upperBound..<rest.endIndex) {
            let block = String(rest[s.upperBound..<e.lowerBound])
            rest = rest[e.upperBound...]
            guard let type = tag("serviceType", in: block), let ctrl = tag("controlURL", in: block) else { continue }
            if type.contains("WANIPConnection") || type.contains("WANPPPConnection"),
               let url = URL(string: ctrl, relativeTo: base)?.absoluteURL {
                found.append((url, type))
            }
        }
        return found.first { $0.1.contains("WANIPConnection") } ?? found.first
    }

    /// SSDP M-SEARCH: ищем роутеры в локальной сети.
    private static func ssdpSearch() -> [URL] {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return [] }
        defer { close(fd) }
        var tv = timeval(tv_sec: 0, tv_usec: 700_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var dest = sockaddr_in()
        dest.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        dest.sin_family = sa_family_t(AF_INET)
        dest.sin_port = in_port_t(UInt16(1900).bigEndian)
        inet_pton(AF_INET, "239.255.255.250", &dest.sin_addr)

        let targets = ["urn:schemas-upnp-org:device:InternetGatewayDevice:1",
                       "urn:schemas-upnp-org:service:WANIPConnection:1",
                       "urn:schemas-upnp-org:device:InternetGatewayDevice:2"]
        for st in targets {
            let msg = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\nST: \(st)\r\n\r\n"
            _ = msg.withCString { ptr in
                withUnsafePointer(to: &dest) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(fd, ptr, strlen(ptr), 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }
        var result: [URL] = []
        var buf = [UInt8](repeating: 0, count: 2048)
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            let n = recv(fd, &buf, buf.count, 0)
            if n <= 0 { if result.isEmpty { continue } else { break } }
            let text = String(decoding: buf[0..<n], as: UTF8.self)
            for line in text.components(separatedBy: "\r\n") where line.lowercased().hasPrefix("location:") {
                let v = line.dropFirst("location:".count).trimmingCharacters(in: .whitespaces)
                if let u = URL(string: v), !result.contains(u) { result.append(u) }
            }
        }
        return result
    }
}
