import AppKit
import HostDeckCore
import SwiftTerm

struct Session: Identifiable, Equatable {
    let id = UUID()
    let hostID: UUID
    let title: String
    let proto: Proto
    var exited = false
}

enum Filter: Hashable {
    case all, favorites, recent, group(String), proto(Proto), tag(String)
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    @Published var hosts: [RemoteHost] = []
    @Published var sessions: [Session] = []
    /// nil = the Hosts tab
    @Published var activeSession: UUID?
    @Published var split = false
    @Published var broadcast = false
    @Published var notice: String?
    /// Last online check per host: true = its port answered. Missing = not checked yet.
    @Published var online: [UUID: Bool] = [:]
    @Published var paletteOpen = false
    private var statusTimer: Timer?

    private let file = HostFile.standard
    /// The live view of each open tab: a terminal or an RDP screen.
    private var views: [UUID: NSView] = [:]

    private init() {
        do { hosts = try file.load() } catch {
            // Keep the unreadable file aside instead of overwriting it on next save.
            let bad = file.url.appendingPathExtension("broken-\(Int(Date().timeIntervalSince1970))")
            try? FileManager.default.moveItem(at: file.url, to: bad)
            notice = "Your hosts file could not be read, so it was set aside as \(bad.lastPathComponent)."
        }
        refreshStatus()
        statusTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated { AppModel.shared.refreshStatus() }
        }
    }

    /// Checks every host's port in the background (Settings → General can turn this off).
    func refreshStatus() {
        guard UserDefaults.standard.object(forKey: "checkOnline") as? Bool ?? true else { online = [:]; return }
        for h in hosts {
            let id = h.id, address = h.address, port = h.port
            Task { let up = await Reachability.check(address, port); self.online[id] = up }
        }
    }

    // MARK: hosts

    func save() {
        do { try file.save(hosts) } catch { notice = "Could not save hosts: \(error.localizedDescription)" }
    }

    func upsert(_ host: RemoteHost) {
        if let i = hosts.firstIndex(where: { $0.id == host.id }) { hosts[i] = host } else { hosts.append(host) }
        save()
        let id = host.id
        Task { let up = await Reachability.check(host.address, host.port); self.online[id] = up }
    }

    func delete(_ host: RemoteHost) {
        host.identities.forEach { SavedPasswords.delete($0.id.uuidString) }
        hosts.removeAll { $0.id == host.id }
        save()
    }

    var groups: [String] { Array(Set(hosts.map(\.group).filter { !$0.isEmpty })).sorted() }
    /// Every tag in use, first spelling wins, sorted.
    var tags: [String] {
        var seen = Set<String>()
        return hosts.flatMap(\.tagList).filter { seen.insert($0.lowercased()).inserted }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func hosts(for filter: Filter, search: String) -> [RemoteHost] {
        var list: [RemoteHost]
        switch filter {
        case .all: list = hosts
        case .favorites: list = hosts.filter(\.favorite)
        case .recent: list = hosts.filter { $0.lastConnected != nil }.sorted { $0.lastConnected! > $1.lastConnected! }
        case .group(let g): list = hosts.filter { $0.group == g }
        case .proto(let p): list = hosts.filter { $0.proto == p }
        case .tag(let t): list = hosts.filter { $0.tagList.contains { $0.caseInsensitiveCompare(t) == .orderedSame } }
        }
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return list }
        return list.filter { h in
            h.name.lowercased().contains(q) || h.address.lowercased().contains(q) || h.group.lowercased().contains(q)
                || h.identities.contains { $0.username.lowercased().contains(q) } || h.tagList.contains { $0.lowercased().contains(q) }
        }
    }

    /// Returns a short summary for the user.
    func importSSHConfig() -> String {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh/config")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return "No ~/.ssh/config found." }
        return add(SSHConfigImport.parse(text), from: "~/.ssh/config")
    }

    func importRDPFiles(_ urls: [URL]) -> String {
        let found = urls.compactMap { url -> RemoteHost? in
            guard let data = try? Data(contentsOf: url), let text = RDPFileImport.text(from: data) else { return nil }
            return RDPFileImport.parse(text, name: url.deletingPathExtension().lastPathComponent)
        }
        let skipped = urls.count - found.count
        return add(found, from: "the .rdp files") + (skipped > 0 ? " \(skipped) file(s) could not be read." : "")
    }

    private func add(_ incoming: [RemoteHost], from source: String) -> String {
        let r = HostMerge.merge(incoming, into: hosts)
        hosts = r.hosts
        save()
        if r.newHosts == 0 && r.newUsers == 0 { return "Nothing new in \(source)." }
        return "Added \(r.newHosts) host(s) and \(r.newUsers) user(s) to existing hosts from \(source)."
    }

    // MARK: connecting

    func connectAll(_ host: RemoteHost) {
        if host.identities.isEmpty { connect(host, nil) } else { host.identities.forEach { connect(host, $0) } }
    }

    /// `password` skips the saved one, for a retry after Windows refused the saved one.
    func connect(_ host: RemoteHost, _ who: Identity?, password typed: String? = nil) {
        let plan: LaunchPlan
        do { plan = try Launcher.plan(host, who) } catch {
            notice = "Could not start \(host.proto.rawValue) session: \(error.localizedDescription)"
            return
        }
        if let i = hosts.firstIndex(where: { $0.id == host.id }) { hosts[i].lastConnected = Date(); save() }

        switch plan {
        case .open(let url):
            if !NSWorkspace.shared.open(url) { notice = "macOS could not open \(url.absoluteString)." }
        case .rdp(let address, let port, let username, let domain):
            guard let password = typed ?? rdpPassword(host, who) else { return }
            let s = Session(hostID: host.id, title: (who.map { "\($0.username)@" } ?? "") + host.address, proto: .rdp)
            let view = RDPSessionView(frame: NSRect(x: 0, y: 0, width: 1280, height: 800))
            view.onEnded = { [weak self] code, message in
                guard let self else { return }
                if Self.isRefusedLogin(code) {
                    // Wrong user name or password: ask again instead of leaving a dead tab.
                    self.close(s.id)
                    let why = "Windows refused this user name or password on \(host.displayName) (\(host.address)). "
                        + "If you sign in to that PC with a PIN or a Microsoft account, use the account's password here, "
                        + "and the email address (MicrosoftAccount\\you@example.com) as the user name."
                    if let pw = self.rdpPassword(host, who, reason: why) { self.connect(host, who, password: pw) }
                    return
                }
                self.markExited(s.id)
                if let message { self.notice = "\(s.title): \(message)" }
            }
            // Ask the server for a desktop the size of the tab area.
            let area = NSApp.keyWindow?.contentLayoutRect.size ?? CGSize(width: 1280, height: 800)
            guard view.start(host: address, port: port, username: username, domain: domain, password: password,
                             size: CGSize(width: area.width, height: area.height - 46)) else {
                notice = "Could not start the RDP connection."
                return
            }
            views[s.id] = view
            sessions.append(s)
            activeSession = s.id

        case .terminal(let exe, var args):
            var env = Terminal.getEnvironmentVariables(termName: "xterm-256color")
            for k in ["PATH", "SSH_AUTH_SOCK"] { if let v = ProcessInfo.processInfo.environment[k] { env.append("\(k)=\(v)") } }
            if let who, who.hasSavedPassword, SavedPasswords.has(who.id.uuidString), let me = Bundle.main.executablePath {
                env += ["SSH_ASKPASS=\(me)", "SSH_ASKPASS_REQUIRE=force", "HOSTDECK_ASKPASS_ID=\(who.id.uuidString)"]
                // askpass cannot answer the "trust this host?" question, so trust on first use; a CHANGED host key is still refused.
                // One try only, so a wrong saved password cannot lock the account.
                args = ["-o", "StrictHostKeyChecking=accept-new", "-o", "NumberOfPasswordPrompts=1"] + args
            }
            let title = (who.map { "\($0.username)@" } ?? "") + host.address
            let s = Session(hostID: host.id, title: title, proto: host.proto)
            let view = SessionTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
            view.model = self
            view.sessionID = s.id
            views[s.id] = view
            sessions.append(s)
            activeSession = s.id
            view.startProcess(executable: exe, args: args, environment: env)
        }
    }

    func view(for id: UUID) -> NSView? { views[id] }

    /// FreeRDP's "logon failed" / "wrong password" connect errors (error.h: CONNECT class 2, codes 0x14, 0x15).
    static func isRefusedLogin(_ code: UInt32) -> Bool {
        code >> 16 == 2 && (code & 0xFFFF == 0x14 || code & 0xFFFF == 0x15)
    }

    /// Saved password, or ask for one. nil = the user cancelled. A `reason` always asks, to replace a refused password.
    private func rdpPassword(_ host: RemoteHost, _ who: Identity?, reason: String? = nil) -> String? {
        if reason == nil, let who, who.hasSavedPassword, let pw = SavedPasswords.password(for: who.id.uuidString) { return pw }
        let alert = NSAlert()
        alert.messageText = "Password for \(who?.username.isEmpty == false ? who!.username : "this PC")"
        alert.informativeText = reason ?? "\(host.displayName) (\(host.address))"
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        let remember = NSButton(checkboxWithTitle: "Save password", target: nil, action: nil)
        remember.state = .on
        let stack = NSStackView(views: [field, remember])
        stack.orientation = .vertical; stack.alignment = .leading
        stack.frame = NSRect(x: 0, y: 0, width: 260, height: 52)
        alert.accessoryView = stack
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let pw = field.stringValue
        if remember.state == .on, !pw.isEmpty, let who, SavedPasswords.set(pw, for: who.id.uuidString),
           let h = hosts.firstIndex(where: { $0.id == host.id }), let i = hosts[h].identities.firstIndex(where: { $0.id == who.id }) {
            hosts[h].identities[i].hasSavedPassword = true
            save()
        }
        return pw
    }

    /// Fallback: open the session in another installed RDP app.
    func openInExternalRDPApp(_ host: RemoteHost, _ who: Identity?) {
        do {
            if !NSWorkspace.shared.open(try Launcher.externalRDP(host, who)) {
                notice = "No other app on this Mac opens RDP files. Microsoft's free Windows App can, from the Mac App Store."
            }
        } catch { notice = error.localizedDescription }
    }

    func close(_ id: UUID) {
        (views[id] as? SessionTerminalView)?.terminate()
        (views[id] as? RDPSessionView)?.stop()
        views[id] = nil
        sessions.removeAll { $0.id == id }
        if activeSession == id { activeSession = sessions.last?.id }
    }

    func markExited(_ id: UUID) {
        if let i = sessions.firstIndex(where: { $0.id == id }) { sessions[i].exited = true }
    }

    /// Sessions shown together: in split mode every open session on the active session's host.
    var visibleSessions: [Session] {
        guard let active = sessions.first(where: { $0.id == activeSession }) else { return [] }
        return split ? sessions.filter { $0.hostID == active.hostID } : [active]
    }

    /// Typing in one pane goes to every visible pane while broadcast is on.
    func broadcastTargets(from id: UUID) -> [SessionTerminalView] {
        guard broadcast, split else { return [] }
        return visibleSessions.filter { $0.id != id && !$0.exited }.compactMap { views[$0.id] as? SessionTerminalView }
    }
}

final class SessionTerminalView: LocalProcessTerminalView {
    weak var model: AppModel?
    var sessionID = UUID()
    private let watcher = ExitWatcher()

    override init(frame: CGRect) {
        super.init(frame: frame)
        watcher.owner = self
        processDelegate = watcher
        font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        applyTheme()
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyTheme()
    }

    /// White terminal in light mode, graphite in dark, teal caret: SwiftTerm needs concrete colours.
    private func applyTheme() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            nativeBackgroundColor = Theme.terminalBG.usingColorSpace(.sRGB) ?? .black
            nativeForegroundColor = Theme.terminalFG.usingColorSpace(.sRGB) ?? .white
            caretColor = Theme.accentNS.usingColorSpace(.sRGB) ?? .systemTeal
        }
    }

    override func send(source: TerminalView, data: ArraySlice<UInt8>) {
        super.send(source: source, data: data)
        MainActor.assumeIsolated {
            model?.broadcastTargets(from: sessionID).forEach { $0.process.send(data: data) }
        }
    }

    func ended(_ exitCode: Int32?) {
        feed(text: "\r\n\u{1B}[2m[session ended\(exitCode.map { " · exit \($0)" } ?? "")]\u{1B}[0m\r\n")
        MainActor.assumeIsolated { model?.markExited(sessionID) }
    }
}

/// Separate object because LocalProcessTerminalView already has methods with the delegate's names.
private final class ExitWatcher: LocalProcessTerminalViewDelegate {
    weak var owner: SessionTerminalView?
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func processTerminated(source: TerminalView, exitCode: Int32?) {
        DispatchQueue.main.async { [weak self] in self?.owner?.ended(exitCode) }
    }
}
