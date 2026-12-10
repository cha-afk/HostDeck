import Foundation

public enum RDPFileImport {
    /// Reads the text of a .rdp file. Windows usually saves these as UTF-16 with a BOM.
    public static func text(from data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) { return String(data: data, encoding: .utf16LittleEndian).map { $0.replacingOccurrences(of: "\u{FEFF}", with: "") } }
        if data.starts(with: [0xFE, 0xFF]) { return String(data: data, encoding: .utf16BigEndian).map { $0.replacingOccurrences(of: "\u{FEFF}", with: "") } }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    public static func parse(_ text: String, name: String) -> RemoteHost? {
        var fields: [String: String] = [:]
        for line in text.components(separatedBy: .newlines) {
            // "key:type:value"; the value itself may contain ":"
            let parts = line.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count == 3 else { continue }
            fields[parts[0].trimmingCharacters(in: .whitespaces).lowercased()] = parts[2].trimmingCharacters(in: .whitespaces)
        }
        guard let full = fields["full address"] ?? fields["alternate full address"], !full.isEmpty else { return nil }
        var address = full, port = Int(fields["server port"] ?? "") ?? 3389
        if address.hasPrefix("["), let close = address.firstIndex(of: "]") {
            let after = address[address.index(after: close)...]
            if after.hasPrefix(":"), let p = Int(after.dropFirst()) { port = p }
            address = String(address[address.index(after: address.startIndex)..<close])
        } else if address.filter({ $0 == ":" }).count == 1, let c = address.firstIndex(of: ":") {
            guard let p = Int(address[address.index(after: c)...]) else { return nil }
            port = p; address = String(address[..<c])
        }
        var host = RemoteHost(name: name, address: address, port: port, proto: .rdp, group: "Imported")
        if let u = fields["username"], !u.isEmpty { host.identities = [Identity(username: u)] }
        guard (1...65535).contains(port), host.problem == nil else { return nil }
        return host
    }
}

public enum HostMerge {
    /// Adds imported hosts. A host already saved with the same protocol, address and port
    /// gets the new usernames added to it instead of a duplicate entry.
    public static func merge(_ incoming: [RemoteHost], into existing: [RemoteHost]) -> (hosts: [RemoteHost], newHosts: Int, newUsers: Int) {
        var hosts = existing, newHosts = 0, newUsers = 0
        func key(_ h: RemoteHost) -> String { "\(h.proto.rawValue)|\(h.address.lowercased())|\(h.port)" }
        for h in incoming where h.problem == nil {
            if let i = hosts.firstIndex(where: { key($0) == key(h) }) {
                for who in h.identities where !hosts[i].identities.contains(where: { $0.username == who.username }) {
                    hosts[i].identities.append(who); newUsers += 1
                }
            } else {
                hosts.append(h); newHosts += 1
            }
        }
        return (hosts, newHosts, newUsers)
    }
}
