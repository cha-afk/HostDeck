import Foundation

/// How to start one session for a host + identity.
public enum LaunchPlan: Equatable {
    /// Run in an embedded terminal tab.
    case terminal(executable: String, args: [String])
    /// Hand off to the macOS app that opens this file or URL.
    case open(URL)
    /// Embedded RDP tab.
    case rdp(host: String, port: Int, username: String, domain: String)
}

public struct LaunchError: LocalizedError, Equatable {
    public let message: String
    public var errorDescription: String? { message }
}

public enum Launcher {
    public static func plan(_ host: RemoteHost, _ who: Identity?, tempDir: URL = FileManager.default.temporaryDirectory) throws -> LaunchPlan {
        let user = who?.username ?? ""
        // Checked again here because hosts.json can be edited by hand.
        if let p = InputCheck.problem(address: host.address, usernames: [user]) { throw LaunchError(message: p) }
        let target = user.isEmpty ? host.address : "\(user)@\(host.address)"
        switch host.proto {
        case .ssh:
            return .terminal(executable: "/usr/bin/ssh", args: ["-p", String(host.port), "--", target])
        case .sftp:
            return .terminal(executable: "/usr/bin/sftp", args: ["-P", String(host.port), "--", target])
        case .vnc:
            // macOS Screen Sharing handles vnc:// and asks for the password itself.
            var c = URLComponents(); c.scheme = "vnc"; c.host = bracketed(host.address); c.port = host.port
            if !user.isEmpty { c.user = user }
            guard let url = c.url else { throw LaunchError(message: "\(host.address) is not a valid VNC address.") }
            return .open(url)
        case .rdp:
            let (name, domain) = splitDomain(user)
            return .rdp(host: host.address, port: host.port, username: name, domain: domain)
        }
    }

    /// Opens the session in another installed RDP app (e.g. Windows App) through a .rdp file.
    public static func externalRDP(_ host: RemoteHost, _ who: Identity?, tempDir: URL = FileManager.default.temporaryDirectory) throws -> URL {
        let user = who?.username ?? ""
        if let p = InputCheck.problem(address: host.address, usernames: [user]) { throw LaunchError(message: p) }
        let file = tempDir.appendingPathComponent("\(host.id.uuidString)-\(who?.id.uuidString ?? "none").rdp")
        try rdpFile(host, user: user).write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    /// "OFFICE\\admin" → ("admin", "OFFICE"). "admin@office.local" stays whole: Windows accepts that form as is.
    public static func splitDomain(_ user: String) -> (String, String) {
        guard let i = user.firstIndex(of: "\\") else { return (user, "") }
        return (String(user[user.index(after: i)...]), String(user[..<i]))
    }

    /// IPv6 literals need [brackets] next to a port.
    static func bracketed(_ a: String) -> String { a.contains(":") && !a.hasPrefix("[") ? "[\(a)]" : a }

    public static func rdpFile(_ host: RemoteHost, user: String) -> String {
        var lines = ["full address:s:\(bracketed(host.address)):\(host.port)", "prompt for credentials:i:1", "screen mode id:i:1", "use multimon:i:0", "dynamic resolution:i:1"]
        if !user.isEmpty { lines.append("username:s:\(user)") }
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}

/// Parses quick-connect text like "ssh root@1.2.3.4:2222", "rdp admin@pc", "user@host".
public struct QuickConnect: Equatable {
    public var proto: Proto, user: String, address: String, port: Int

    public init(proto: Proto, user: String, address: String, port: Int) {
        self.proto = proto; self.user = user; self.address = address; self.port = port
    }

    public static func parse(_ text: String) -> QuickConnect? {
        var rest = text.trimmingCharacters(in: .whitespaces)
        var proto = Proto.ssh
        // "ssh://user@host" or "ssh user@host"
        if let r = rest.range(of: "://") {
            guard let p = Proto(rawValue: rest[..<r.lowerBound].uppercased()) else { return nil }
            proto = p; rest = String(rest[r.upperBound...])
        } else if let sp = rest.firstIndex(of: " "), let p = Proto(rawValue: rest[..<sp].uppercased()) {
            proto = p; rest = rest[sp...].trimmingCharacters(in: .whitespaces)
        }
        guard !rest.isEmpty, !rest.contains(" ") else { return nil }
        var user = ""
        if let at = rest.lastIndex(of: "@") { user = String(rest[..<at]); rest = String(rest[rest.index(after: at)...]) }
        var port = proto.defaultPort
        // host:port, but leave bare IPv6 like ::1 alone; [v6]:port is supported
        if rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
            let after = rest[rest.index(after: close)...]
            if after.hasPrefix(":") { guard let p = Int(after.dropFirst()) else { return nil }; port = p }
            rest = String(rest[rest.index(after: rest.startIndex)..<close])
        } else if rest.filter({ $0 == ":" }).count == 1, let c = rest.firstIndex(of: ":") {
            guard let p = Int(rest[rest.index(after: c)...]) else { return nil }
            port = p; rest = String(rest[..<c])
        }
        guard !rest.isEmpty, (1...65535).contains(port), InputCheck.isSafe(rest), InputCheck.isSafe(user) else { return nil }
        return QuickConnect(proto: proto, user: user, address: rest, port: port)
    }

    public var host: RemoteHost {
        RemoteHost(name: "", address: address, port: port, proto: proto, identities: user.isEmpty ? [] : [Identity(username: user)])
    }
}
