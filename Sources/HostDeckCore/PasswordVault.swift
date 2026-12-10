import CryptoKit
import Foundation

/// Saved passwords, encrypted with AES-GCM in one file (id -> password). The key is passed in.
public struct PasswordVault {
    public enum Failure: Error { case unreadable }

    public let url: URL
    private let key: SymmetricKey
    public init(url: URL, key: SymmetricKey) { self.url = url; self.key = key }

    public static var standardURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HostDeck/passwords.vault")
    }

    /// Missing file = no passwords yet. A file that can't be decrypted throws (wrong key, damaged file).
    public func load() throws -> [String: String] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        do {
            let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
            return try JSONDecoder().decode([String: String].self, from: AES.GCM.open(box, using: key))
        } catch { throw Failure.unreadable }
    }

    public func save(_ passwords: [String: String]) throws {
        let sealed = try AES.GCM.seal(JSONEncoder().encode(passwords), using: key)
        guard let data = sealed.combined else { throw Failure.unreadable }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)  // ssh's askpass may read it while the app writes
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// Moves an unreadable file aside so it's never overwritten; returns where it went.
    @discardableResult
    public func setAside() -> URL? {
        let dest = url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).vault")
        return (try? FileManager.default.moveItem(at: url, to: dest)) != nil ? dest : nil
    }
}
