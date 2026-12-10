import Foundation

public enum Proto: String, Codable, CaseIterable, Identifiable {
    case ssh = "SSH", rdp = "RDP", vnc = "VNC", sftp = "SFTP"
    public var id: String { rawValue }
    public var defaultPort: Int {
        switch self { case .ssh, .sftp: 22; case .rdp: 3389; case .vnc: 5900 }
    }
    /// True when the session runs inside our own terminal tab.
    public var isTerminal: Bool { self == .ssh || self == .sftp }
    /// True when HostDeck can use a password saved by HostDeck (VNC: Screen Sharing keeps its own).
    public var savesPassword: Bool { self != .vnc }
}

/// One login on a host. A host can have many, so one IP serves several users.
public struct Identity: Codable, Identifiable, Hashable {
    public var id = UUID()
    public var username: String
    /// Password lives in HostDeck's encrypted password file under `id`, never in hosts.json.
    public var hasSavedPassword = false
    public init(username: String) { self.username = username }
}

public struct RemoteHost: Codable, Identifiable, Hashable {
    public var id = UUID()
    public var name: String
    public var address: String
    public var port: Int
    public var proto: Proto
    public var group: String = ""
    public var favorite = false
    public var identities: [Identity] = []
    public var lastConnected: Date?
    /// Label colour name (see HostColor); nil = none. Optional so hosts.json files from before still load.
    public var color: String?
    /// Free labels like "prod" or "client-a". Optional for the same reason.
    public var tags: [String]?

    public init(name: String, address: String, port: Int? = nil, proto: Proto, group: String = "", identities: [Identity] = []) {
        self.name = name; self.address = address; self.proto = proto
        self.port = port ?? proto.defaultPort; self.group = group; self.identities = identities
    }

    public var displayName: String { name.isEmpty ? address : name }
    public var tagList: [String] { tags ?? [] }
}

/// Colours a host can be marked with, to tell production from test at a glance.
public enum HostColor: String, CaseIterable, Identifiable {
    case red, orange, yellow, green, teal, blue, purple, pink, gray
    public var id: String { rawValue }
}

public enum Tags {
    /// "prod, Client A ,prod" → ["prod", "Client A"]: trimmed, no blanks, no repeats (case ignored).
    public static func parse(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}

/// Loads and saves hosts as JSON. No secrets in this file.
public struct HostFile {
    public let url: URL
    public init(url: URL) { self.url = url }

    public static var standard: HostFile {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HostDeck", isDirectory: true)
        return HostFile(url: dir.appendingPathComponent("hosts.json"))
    }

    public func load() throws -> [RemoteHost] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try d.decode([RemoteHost].self, from: Data(contentsOf: url))
    }

    public func save(_ hosts: [RemoteHost]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try e.encode(hosts).write(to: url, options: .atomic)  // atomic: a crash mid-write never leaves a half file
    }
}

/// Addresses and usernames end up in ssh arguments and .rdp files, so refuse anything
/// that could be read as an option (leading "-") or start a new line / argument.
public enum InputCheck {
    private static let bad = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)

    public static func isSafe(_ s: String) -> Bool {
        !s.hasPrefix("-") && s.unicodeScalars.allSatisfy { !bad.contains($0) }
    }

    public static func problem(address: String, usernames: [String]) -> String? {
        if address.isEmpty { return "Enter an address." }
        if !isSafe(address) { return "The address can't start with \"-\" or contain spaces or line breaks." }
        if let u = usernames.first(where: { !isSafe($0) }) {
            return "Username \"\(u)\" can't start with \"-\" or contain spaces or line breaks."
        }
        return nil
    }
}

public extension RemoteHost {
    var problem: String? { InputCheck.problem(address: address, usernames: identities.map(\.username)) }
}
