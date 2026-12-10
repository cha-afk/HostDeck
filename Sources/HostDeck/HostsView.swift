import SwiftUI
import UniformTypeIdentifiers
import HostDeckCore

struct HostsView: View {
    @EnvironmentObject var model: AppModel
    @State private var filter: Filter? = .all
    @State private var selection: UUID?
    @State private var search = ""
    @State private var editing: RemoteHost?

    var body: some View {
        NavigationSplitView {
            List(selection: $filter) {
                Section("Library") {
                    row("All hosts", "server.rack", .all)
                    row("Favorites", "star", .favorites)
                    row("Recent", "clock", .recent)
                }
                if !model.groups.isEmpty {
                    Section("Groups") { ForEach(model.groups, id: \.self) { row($0, "folder", .group($0)) } }
                }
                if !model.tags.isEmpty {
                    Section("Tags") { ForEach(model.tags, id: \.self) { row($0, "tag", .tag($0)) } }
                }
                Section("Protocols") {
                    ForEach(Proto.allCases) { p in
                        row(p.rawValue, Theme.symbol(p), .proto(p), tint: Theme.color(p))
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 2) {
                    Divider().padding(.bottom, 4)
                    SettingsButton { footerRow("Settings", "gearshape") }.buttonStyle(.plain)
                    AboutButton { footerRow("About & Credits", "info.circle") }.buttonStyle(.plain)
                }
                .padding(.horizontal, 10).padding(.bottom, 10)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        } content: {
            let list = model.hosts(for: filter ?? .all, search: search)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 20, weight: .bold))
                        Text("\(list.count) \(list.count == 1 ? "host" : "hosts")").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Menu {
                        Button("From ~/.ssh/config") { model.notice = model.importSSHConfig() }
                        Button("From .rdp files…") { importRDP() }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help("Import hosts").accessibilityLabel("Import hosts")
                    Button { editing = RemoteHost(name: "", address: "", proto: .ssh) } label: {
                        Label("New", systemImage: "plus").font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .help("New host")
                }
                .padding(.horizontal, 14).padding(.top, 12)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search name, IP or user", text: $search).textFieldStyle(.plain)
                }
                .padding(.horizontal, 10).frame(height: 30).card()
                .padding(.horizontal, 12).padding(.vertical, 10)
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(list) { h in
                            HostRow(host: h, selected: selection == h.id)
                                .contentShape(Rectangle())
                                .onTapGesture { selection = h.id }
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(.isButton)
                                .accessibilityAction { selection = h.id }
                                .contextMenu {
                                    Button("Connect all") { model.connectAll(h) }
                                    Button("Edit…") { editing = h }
                                    Button(h.favorite ? "Remove from Favorites" : "Add to Favorites") { var c = h; c.favorite.toggle(); model.upsert(c) }
                                    Divider()
                                    Button("Delete", role: .destructive) { model.delete(h); if selection == h.id { selection = nil } }
                                }
                        }
                    }
                    .padding(.horizontal, 12).padding(.bottom, 12)
                }
                .overlay {
                    if model.hosts.isEmpty {
                        EmptyState(newHost: { editing = RemoteHost(name: "", address: "", proto: .ssh) })
                    } else if list.isEmpty {
                        Text("No hosts here").foregroundStyle(.secondary)
                    }
                }
            }
            .background(Theme.canvas)
            .navigationSplitViewColumnWidth(min: 300, ideal: 360)
        } detail: {
            Group {
                if let h = model.hosts.first(where: { $0.id == selection }) {
                    HostDetail(host: h, edit: { editing = h })
                } else {
                    Text(model.hosts.isEmpty ? "" : "Select a host").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.canvas)
        }
        .sheet(item: $editing) { h in
            HostEditor(host: h) { saved in
                model.upsert(saved)
                selection = saved.id
            }
        }
    }

    private var title: String {
        switch filter ?? .all {
        case .all: "All hosts"
        case .favorites: "Favorites"
        case .recent: "Recent"
        case .group(let g): g
        case .proto(let p): "\(p.rawValue) hosts"
        case .tag(let t): "#\(t)"
        }
    }

    private func importRDP() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [UTType(filenameExtension: "rdp") ?? .data]
        panel.message = "Pick one or more .rdp files. Files for the same PC become one host with several users."
        if panel.runModal() == .OK { model.notice = model.importRDPFiles(panel.urls) }
    }

    /// Settings / About line at the bottom of the sidebar.
    private func footerRow(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon).font(.system(size: 13)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8).frame(height: 28).contentShape(Rectangle())
    }

    private func row(_ title: String, _ icon: String, _ f: Filter, tint: Color? = nil) -> some View {
        let n = model.hosts(for: f, search: "").count
        return HStack {
            Label { Text(title) } icon: { Image(systemName: icon).foregroundStyle(tint ?? .secondary) }
            Spacer()
            if n > 0 {
                Text("\(n)").font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(tint ?? .secondary)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Capsule().fill((tint ?? .secondary).opacity(0.14)))
            }
        }
        .tag(f)
    }
}

struct HostRow: View {
    @EnvironmentObject var model: AppModel
    let host: RemoteHost
    var selected = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ProtoTile(proto: host.proto)
                .overlay(alignment: .bottomTrailing) { StatusDot(up: model.online[host.id]).offset(x: 3, y: 3) }
            VStack(alignment: .leading, spacing: 4) {
                Text(host.displayName).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                Text(verbatim: host.port == host.proto.defaultPort ? host.address : "\(host.address):\(host.port)")
                    .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 3) {
                    ForEach(host.identities.prefix(5)) { Avatar(name: $0.username, size: 20) }
                    if host.identities.count > 5 {
                        Text("+\(host.identities.count - 5)").font(.caption2).foregroundStyle(.secondary).padding(.leading, 8)
                    }
                    ForEach(host.tagList.prefix(2), id: \.self) { TagChip(text: $0) }.padding(.leading, 4)
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 8) {
                ProtoBadge(proto: host.proto)
                Button { var c = host; c.favorite.toggle(); model.upsert(c) } label: {
                    Image(systemName: host.favorite ? "star.fill" : "star")
                        .foregroundStyle(host.favorite ? Theme.accent : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(host.favorite ? "Remove from Favorites" : "Add to Favorites")
            }
        }
        .padding(12)
        .card(selected: selected)
        .overlay(alignment: .leading) {
            // Colour mark: a stripe down the card's left edge.
            if let c = Theme.hostColor(host.color) {
                UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10).fill(c).frame(width: 5)
            }
        }
    }
}

struct HostDetail: View {
    @EnvironmentObject var model: AppModel
    let host: RemoteHost
    let edit: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top, spacing: 16) {
                    ProtoTile(proto: host.proto, size: 64)
                        .overlay(alignment: .bottomTrailing) { StatusDot(up: model.online[host.id], size: 14).offset(x: 4, y: 4) }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            if let c = Theme.hostColor(host.color) { Circle().fill(c).frame(width: 12, height: 12) }
                            Text(host.displayName).font(.system(size: 24, weight: .bold))
                        }
                        HStack(spacing: 8) {
                            Text(verbatim: "\(host.address):\(host.port)")
                                .font(.system(size: 13, design: .monospaced)).foregroundStyle(.secondary)
                            if let up = model.online[host.id] {
                                Text(up ? "Online" : "Offline").font(.caption.weight(.semibold))
                                    .foregroundStyle(up ? Color.green : .secondary)
                            }
                        }
                        HStack(spacing: 6) {
                            ProtoBadge(proto: host.proto)
                            if !host.group.isEmpty {
                                Label(host.group, systemImage: "folder").font(.caption)
                                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                                    .overlay(Capsule().stroke(Theme.stroke))
                            }
                            ForEach(host.tagList, id: \.self) { TagChip(text: $0) }
                        }
                    }
                    Spacer()
                    Button(action: edit) { Label("Edit", systemImage: "pencil") }
                        .controlSize(.large)
                }

                Button { model.connectAll(host) } label: {
                    Label(host.identities.count > 1 ? "Connect all \(host.identities.count) users" : "Connect", systemImage: "play.fill")
                        .font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 38)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .keyboardShortcut(.defaultAction)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Users (\(host.identities.count))").font(.headline)
                        Spacer()
                        Button(action: edit) { Label("Add user", systemImage: "plus") }
                    }
                    if host.identities.isEmpty {
                        Text("No users yet. Connect asks for one, or add users with Edit.").foregroundStyle(.secondary).font(.callout)
                    }
                    ForEach(host.identities) { who in
                        HStack(spacing: 12) {
                            Avatar(name: who.username, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(who.username.isEmpty ? "(no username)" : who.username).font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                                Text(authText(who)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { model.connect(host, who) } label: {
                                Label("Connect", systemImage: "play.fill").font(.system(size: 12.5, weight: .semibold))
                                    .padding(.horizontal, 4)
                            }
                                .buttonStyle(.borderedProminent).controlSize(.large)
                                .contextMenu {
                                    if host.proto == .rdp { Button("Open in Another RDP App") { model.openInExternalRDPApp(host, who) } }
                                }
                        }
                        .padding(12)
                        .card()
                    }
                }

                if host.proto == .rdp && host.identities.count > 1 {
                    Label {
                        Text("Several users at once on RDP needs Windows Server with Remote Desktop Services. On Windows 10/11 a second login signs out the first.")
                            .foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.color(.vnc))
                    }
                    .font(.callout)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.color(.vnc).opacity(0.12)))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Host details").font(.headline)
                    Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 6) {
                        if !host.group.isEmpty { detail("Group", host.group) }
                        detail("Protocol", host.proto == .vnc ? "VNC · opens in macOS Screen Sharing" : host.proto.rawValue)
                        detail("Address", "\(host.address):\(host.port)")
                        if let last = host.lastConnected { detail("Last connected", last.formatted(.relative(presentation: .named))) }
                    }
                    .font(.callout)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                }
                .padding(.top, 6)
            }
            .padding(28)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)  // centred, no grey strips on wide windows
        }
    }

    private func detail(_ k: String, _ v: String) -> some View {
        GridRow {
            Text(k).foregroundStyle(.secondary)
            Text(v).textSelection(.enabled)
        }
    }

    private func authText(_ who: Identity) -> String {
        switch host.proto {
        case .ssh, .sftp: who.hasSavedPassword ? "Password saved in Keychain" : "SSH key or agent, asks for a password if needed"
        case .rdp: who.hasSavedPassword ? "Password saved in Keychain" : "Asks for the password when connecting"
        case .vnc: "Screen Sharing asks for the password"
        }
    }
}

struct EmptyState: View {
    @EnvironmentObject var model: AppModel
    let newHost: () -> Void
    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
            Text("No hosts yet").font(.title3.weight(.semibold))
            Text("Add one address and as many users as you log in with,\nor press ⌘K and type user@host.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).font(.callout)
            HStack {
                Button("New host", action: newHost).buttonStyle(.borderedProminent)
                Button("Import ~/.ssh/config") { model.notice = model.importSSHConfig() }
            }
        }
        .padding()
    }
}
