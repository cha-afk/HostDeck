import Foundation

/// Reads `RemoteHost` blocks from ~/.ssh/config. Wildcard patterns are skipped.
public enum SSHConfigImport {
    public static func parse(_ text: String) -> [RemoteHost] {
        var out: [RemoteHost] = []
        var aliases: [String] = []
        var opts: [String: String] = [:]
        func flush() {
            for a in aliases where !a.contains("*") && !a.contains("?") && !a.hasPrefix("!") {
                var h = RemoteHost(name: a, address: opts["hostname"] ?? a, port: Int(opts["port"] ?? "") ?? 22, proto: .ssh, group: "Imported")
                if let u = opts["user"] { h.identities = [Identity(username: u)] }
                out.append(h)
            }
            aliases = []; opts = [:]
        }
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" || $0 == "=" })
            guard parts.count == 2 else { continue }
            let key = parts[0].lowercased(), value = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: " \t=\""))
            switch key {
            case "host": flush(); aliases = value.split(separator: " ").map(String.init)
            case "match": flush()
            default: if !aliases.isEmpty, opts[key] == nil { opts[key] = value }  // ssh uses the first value it sees
            }
        }
        flush()
        return out
    }
}
