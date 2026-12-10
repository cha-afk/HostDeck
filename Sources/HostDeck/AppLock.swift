import AppKit
import LocalAuthentication
import SwiftUI

/// Settings → "Require Touch ID or password": HostDeck locks when it opens and after 5 minutes in the background.
@MainActor
final class AppLock: ObservableObject {
    static let shared = AppLock()
    @Published private(set) var locked = false
    private var leftAt: Date?
    private var asking = false
    private static let awayLimit: TimeInterval = 5 * 60

    private var enabled: Bool { UserDefaults.standard.bool(forKey: "lockEnabled") }

    private init() {
        if enabled { lock() }
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppLock.shared.leftAt = Date() }
        }
        nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppLock.shared.cameBack() }
        }
    }

    private func cameBack() {
        if enabled, let leftAt, Date().timeIntervalSince(leftAt) >= Self.awayLimit { lock() }
        leftAt = nil
        if locked { unlock() }  // ask straight away, like other apps with Touch ID
    }

    func lock() {
        locked = true
        // Keystrokes must not reach a terminal or Windows hidden behind the lock.
        NSApp.windows.forEach { $0.makeFirstResponder(nil) }
    }

    /// Touch ID, or the Mac's login password when there is no Touch ID.
    func unlock() {
        guard locked, !asking, NSApp.isActive else { return }
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            locked = false  // no way to authenticate on this Mac: don't lock the user out
            return
        }
        asking = true
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "unlock HostDeck") { ok, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let lock = AppLock.shared
                    lock.asking = false
                    if ok { lock.locked = false }
                }
            }
        }
    }
}

struct LockScreen: View {
    @ObservedObject var lock: AppLock
    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
            Text("HostDeck is locked").font(.title2.weight(.bold))
            Text("Your sessions are still running.").foregroundStyle(.secondary)
            Button { lock.unlock() } label: {
                Label("Unlock", systemImage: "touchid").font(.system(size: 14, weight: .semibold)).padding(.horizontal, 10)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
        .contentShape(Rectangle())
    }
}
