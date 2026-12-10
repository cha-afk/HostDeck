import CryptoKit
import Foundation
import HostDeckCore
import Security

/// Saved passwords, one per identity id, in HostDeck's own encrypted file (PasswordVault).
/// Only the file's random key is in the Keychain: one item the app creates itself, so macOS never asks for it.
enum SavedPasswords {
    private static let legacyService = "HostDeck"           // old builds: one Keychain item per user
    private static let keyQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "HostDeck Vault",
        kSecAttrAccount as String: "key",
    ]
    /// Old Keychain items we already tried to move, so a "Deny" never asks again (the user types the password instead).
    private static let triedKey = "vaultMigrationTried"

    private static func legacy(_ id: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: legacyService, kSecAttrAccount as String: id]
    }

    /// The vault key; made on first use. nil only if the Keychain refuses (then nothing can be saved).
    private static func key(create: Bool) -> SymmetricKey? {
        var q = keyQuery
        q[kSecReturnData as String] = true
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data, d.count == 32 {
            return SymmetricKey(data: d)
        }
        guard create else { return nil }
        let k = SymmetricKey(size: .bits256)
        var add = keyQuery
        add[kSecValueData as String] = k.withUnsafeBytes { Data($0) }
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess ? k : nil
    }

    private static func vault(create: Bool) -> PasswordVault? {
        // Key gone but a file left over (Keychain reset): set the file aside instead of writing over it.
        if create, key(create: false) == nil, FileManager.default.fileExists(atPath: PasswordVault.standardURL.path) {
            PasswordVault(url: PasswordVault.standardURL, key: SymmetricKey(size: .bits256)).setAside()
        }
        return key(create: create).map { PasswordVault(url: PasswordVault.standardURL, key: $0) }
    }

    /// Read fresh every time: ssh's askpass runs as a separate process and may have written the file.
    private static func all() -> [String: String] {
        guard let v = vault(create: false) else { return [:] }
        do { return try v.load() } catch {
            v.setAside()  // never overwrite passwords we couldn't read
            return [:]
        }
    }

    private static func write(_ passwords: [String: String]) -> Bool {
        guard let v = vault(create: true), (try? v.save(passwords)) != nil else { return false }
        return true
    }

    static func password(for id: String) -> String? {
        if let pw = all()[id] { return pw }
        return migrate(id)
    }

    /// Whether a password is saved, without reading any secret.
    static func has(_ id: String) -> Bool {
        if all()[id] != nil { return true }
        if tried.contains(id) { return false }
        var q = legacy(id)
        q[kSecReturnAttributes as String] = true
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func set(_ password: String, for id: String) -> Bool {
        var p = all(); p[id] = password
        guard write(p) else { return false }
        SecItemDelete(legacy(id) as CFDictionary)
        return true
    }

    static func delete(_ id: String) {
        var p = all()
        if p.removeValue(forKey: id) != nil { _ = write(p) }
        SecItemDelete(legacy(id) as CFDictionary)
    }

    /// A password an older build kept in the Keychain: read it once (macOS may ask one last time),
    /// move it into the vault and remove the Keychain item. If it can't be read, the user is asked as usual.
    private static var tried: [String] { UserDefaults.standard.stringArray(forKey: triedKey) ?? [] }

    private static func migrate(_ id: String) -> String? {
        guard !tried.contains(id) else { return nil }
        UserDefaults.standard.set(tried + [id], forKey: triedKey)
        var q = legacy(id)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data,
              let pw = String(data: d, encoding: .utf8) else { return nil }
        set(pw, for: id)
        return pw
    }
}
