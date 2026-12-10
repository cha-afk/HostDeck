import SwiftUI
import HostDeckCore

struct HostEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var host: RemoteHost
    /// Typed passwords, by identity id. Saved (encrypted) on save only.
    @State private var passwords: [UUID: String] = [:]
    @State private var portText: String
    /// Users removed in this sheet; their saved passwords go only when Save is pressed.
    @State private var removed: [UUID] = []
    @State private var tagsText: String
    let onSave: (RemoteHost) -> Void

    init(host: RemoteHost, onSave: @escaping (RemoteHost) -> Void) {
        var h = host
        if h.identities.isEmpty { h.identities = [Identity(username: "")] }
        _host = State(initialValue: h)
        _portText = State(initialValue: String(host.port))
        _tagsText = State(initialValue: host.tagList.joined(separator: ", "))
        self.onSave = onSave
    }

    private var port: Int? { Int(portText).flatMap { (1...65535).contains($0) ? $0 : nil } }
    private var cleaned: RemoteHost {
        var h = host
        h.address = h.address.trimmingCharacters(in: .whitespacesAndNewlines)
        for i in h.identities.indices { h.identities[i].username = h.identities[i].username.trimmingCharacters(in: .whitespacesAndNewlines) }
        // A row with no username and no password is just an unused blank row.
        h.identities.removeAll { $0.username.isEmpty && (passwords[$0.id] ?? "").isEmpty }
        let tags = Tags.parse(tagsText)
        h.tags = tags.isEmpty ? nil : tags
        return h
    }
    private var problem: String? {
        if port == nil { return "Port must be a number from 1 to 65535." }
        return host.address.isEmpty ? nil : cleaned.problem
    }
    private var valid: Bool { problem == nil && !cleaned.address.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                ProtoTile(proto: host.proto, size: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(host.address.isEmpty ? "New host" : "Edit host").font(.title2.weight(.bold))
                    Text("One address, as many users as you log in with.").foregroundStyle(.secondary).font(.callout)
                }
            }
            .padding(20)
            Divider()

            Form {
                Picker("Protocol", selection: $host.proto) {
                    ForEach(Proto.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: host.proto) { [old = host.proto] new in
                    if portText == String(old.defaultPort) { portText = String(new.defaultPort) }
                }
                TextField("Name", text: $host.name, prompt: Text("Office server"))
                TextField("Address", text: $host.address, prompt: Text("203.0.113.10 or server.example.com"))
                TextField("Port", text: $portText)
                    .foregroundStyle(port == nil ? .red : .primary)
                TextField("Group", text: $host.group, prompt: Text("Production"))
                TextField("Tags", text: $tagsText, prompt: Text("prod, client-a  (comma between tags)"))
                LabeledContent("Colour") {
                    HStack(spacing: 7) {
                        swatch(nil)
                        ForEach(HostColor.allCases) { swatch($0) }
                    }
                }
                Toggle("Favorite", isOn: $host.favorite)

                Section {
                    ForEach($host.identities) { $who in
                        HStack {
                            Avatar(name: who.username, size: 24)
                            TextField("Username", text: $who.username, prompt: Text("username"))
                                .font(.system(.body, design: .monospaced))
                                .labelsHidden()
                            if host.proto.savesPassword {
                                SecureField("Password", text: binding(for: who), prompt: Text(who.hasSavedPassword ? "Saved, type to change" : "Optional"))
                                    .labelsHidden()
                                if who.hasSavedPassword && (passwords[who.id] ?? "").isEmpty {
                                    Label("Saved", systemImage: "lock.fill")
                                        .font(.caption.weight(.medium)).foregroundStyle(Theme.accent)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Capsule().fill(Theme.accent.opacity(0.12)))
                                        .fixedSize()
                                }
                            }
                            Button { remove(who) } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless).accessibilityLabel("Remove user")
                        }
                    }
                    Button { host.identities.append(Identity(username: "")) } label: { Label("Add user", systemImage: "plus") }
                } header: {
                    Text("Users on this host")
                } footer: {
                    if host.proto == .rdp && host.identities.count > 1 {
                        Text("Several users at once on RDP needs Windows Server with Remote Desktop Services. Windows 10/11 allows one session.")
                            .foregroundStyle(Theme.color(.vnc))
                    } else if host.proto.isTerminal {
                        Text("Leave the password empty to use your SSH key or agent. Saved passwords are stored encrypted on this Mac.")
                    } else if host.proto == .rdp {
                        Text("Use DOMAIN\\user for domain accounts. Leave the password empty to be asked when connecting.")
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if let problem { Text(problem).font(.caption).foregroundStyle(.red).lineLimit(2) }
                Button("Save") { save() }.keyboardShortcut(.defaultAction).disabled(!valid)
                    .buttonStyle(.borderedProminent)
            }
            .padding(16)
        }
        .frame(width: 600, height: 680)
    }

    /// One colour choice; nil = no colour.
    private func swatch(_ c: HostColor?) -> some View {
        let on = host.color == c?.rawValue
        return Button { host.color = c?.rawValue } label: {
            Circle().fill(c.map { Theme.hostColor($0) } ?? Color.clear)
                .overlay(Circle().stroke(c == nil ? Color.secondary : .clear, lineWidth: 1))
                .overlay { if c == nil { Image(systemName: "slash.circle").font(.system(size: 9)).foregroundStyle(.secondary) } }
                .frame(width: 18, height: 18)
                .padding(2)
                .overlay(Circle().stroke(on ? Color.primary : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .help(c?.rawValue.capitalized ?? "No colour")
        .accessibilityLabel(c?.rawValue.capitalized ?? "No colour")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func binding(for who: Identity) -> Binding<String> {
        Binding(get: { passwords[who.id] ?? "" }, set: { passwords[who.id] = $0 })
    }

    private func remove(_ who: Identity) {
        host.identities.removeAll { $0.id == who.id }
        passwords[who.id] = nil
        removed.append(who.id)
    }

    private func save() {
        guard let port, valid else { return }
        let blanks = host.identities.map(\.id).filter { id in !cleaned.identities.contains { $0.id == id } }
        host = cleaned
        host.port = port
        (removed + blanks).forEach { SavedPasswords.delete($0.uuidString) }
        for i in host.identities.indices {
            let id = host.identities[i].id
            if !host.proto.savesPassword, host.identities[i].hasSavedPassword {
                SavedPasswords.delete(id.uuidString)  // Screen Sharing keeps its own passwords
                host.identities[i].hasSavedPassword = false
            }
            if let pw = passwords[id], !pw.isEmpty, host.proto.savesPassword {
                if SavedPasswords.set(pw, for: id.uuidString) { host.identities[i].hasSavedPassword = true }
            }
        }
        onSave(host)
        dismiss()
    }
}
