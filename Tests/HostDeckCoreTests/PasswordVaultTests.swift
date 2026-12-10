import CryptoKit
import Foundation
import Testing
@testable import HostDeckCore

struct PasswordVaultTests {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vault-\(UUID().uuidString)")
    var url: URL { dir.appendingPathComponent("passwords.vault") }

    @Test func roundTripIsEncryptedAndPrivate() throws {
        let v = PasswordVault(url: url, key: SymmetricKey(size: .bits256))
        #expect(try v.load() == [:])  // no file yet
        try v.save(["a": "s3cret-pa55", "b": "other"])
        #expect(try v.load() == ["a": "s3cret-pa55", "b": "other"])
        let raw = try Data(contentsOf: url)
        #expect(raw.range(of: Data("s3cret-pa55".utf8)) == nil)  // not stored in plain text
        let perms = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(perms == 0o600)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func wrongKeyOrDamagedFileThrowsAndCanBeSetAside() throws {
        try PasswordVault(url: url, key: SymmetricKey(size: .bits256)).save(["a": "x"])
        let other = PasswordVault(url: url, key: SymmetricKey(size: .bits256))
        #expect(throws: PasswordVault.Failure.self) { try other.load() }
        try Data("not a vault".utf8).write(to: url)
        #expect(throws: PasswordVault.Failure.self) { try other.load() }
        let moved = try #require(other.setAside())
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(FileManager.default.fileExists(atPath: moved.path))
        try? FileManager.default.removeItem(at: dir)
    }
}
