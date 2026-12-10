import SwiftUI
import HostDeckCore

/// ⌘K: type part of a host, user, tag or address, press Return to connect. Also takes user@host for a quick connect.
struct CommandPalette: View {
    @EnvironmentObject var model: AppModel
    @State private var query = ""
    @State private var picked = 0
    @State private var keyMonitor: Any?
    @FocusState private var focused: Bool

    private struct Item: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let proto: Proto
        let color: String?
        let run: () -> Void
    }

    private var items: [Item] {
        var out: [Item] = []
        let q = query.trimmingCharacters(in: .whitespaces)
        // Typed an address: offer it first, so ⌘K + "root@10.0.0.5" + Return still works.
        if q.contains("@") || q.contains("."), let quick = QuickConnect.parse(q) {
            let h = quick.host
            out.append(Item(id: "quick", title: "Connect to \(q)", subtitle: "Quick connect · \(h.proto.rawValue)",
                            proto: h.proto, color: nil) { model.connect(h, h.identities.first) })
        }
        let hosts = model.hosts(for: .all, search: q).sorted {
            ($0.lastConnected ?? .distantPast, $1.displayName) > ($1.lastConnected ?? .distantPast, $0.displayName)
        }
        let lq = q.lowercased()
        for h in hosts {
            let where_ = "\(h.address)\(h.port == h.proto.defaultPort ? "" : ":\(h.port)")"
            if h.identities.count != 1 {
                out.append(Item(id: "\(h.id)", title: h.identities.isEmpty ? h.displayName : "\(h.displayName) · all \(h.identities.count) users",
                                subtitle: where_, proto: h.proto, color: h.color) { model.connectAll(h) })
            }
            // One row per user; when searching for a user, only the matching ones.
            let matching = h.identities.filter { $0.username.lowercased().contains(lq) }
            for who in (lq.isEmpty || matching.isEmpty ? h.identities : matching) {
                out.append(Item(id: "\(h.id)/\(who.id)", title: "\(who.username)@\(h.displayName)", subtitle: where_,
                                proto: h.proto, color: h.color) { model.connect(h, who) })
            }
        }
        return out
    }

    var body: some View {
        let list = items
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 16))
                TextField("Connect to a host, user, tag… or type user@host", text: $query)
                    .textFieldStyle(.plain).font(.system(size: 17))
                    .focused($focused)
                    .onSubmit { run(list) }
                    .onChange(of: query) { _ in picked = 0 }
                Text("esc").font(.caption2.weight(.medium)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16).frame(height: 52)
            Divider()
            if list.isEmpty {
                Text(model.hosts.isEmpty ? "No hosts yet. Type user@host to connect." : "Nothing matches. Type user@host to connect to a new address.")
                    .foregroundStyle(.secondary).font(.callout).frame(maxWidth: .infinity).padding(24)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(list.prefix(50).enumerated()), id: \.element.id) { i, item in
                                row(item, selected: i == picked)
                                    .onTapGesture { picked = i; run(list) }
                            }
                        }
                        .padding(6)
                    }
                    .frame(height: min(340, CGFloat(min(list.count, 50)) * 46 + 10))  // rows are 44 + 2 spacing; shrink to fit
                    .onChange(of: picked) { i in if list.indices.contains(i) { proxy.scrollTo(list[i].id) } }
                }
            }
        }
        .frame(width: 560)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.stroke))
        .shadow(color: .black.opacity(0.25), radius: 30, y: 12)
        .onAppear {
            focused = true
            // Arrow keys and Esc while the field has focus (onKeyPress needs macOS 14).
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                switch e.keyCode {
                case 125: picked = min(picked + 1, max(items.count - 1, 0)); return nil  // down
                case 126: picked = max(picked - 1, 0); return nil                         // up
                case 53: model.paletteOpen = false; return nil                            // esc
                default: return e
                }
            }
        }
        .onDisappear { if let keyMonitor { NSEvent.removeMonitor(keyMonitor) } }
    }

    private func run(_ list: [Item]) {
        guard list.indices.contains(picked) else { return }
        model.paletteOpen = false
        list[picked].run()
    }

    private func row(_ item: Item, selected: Bool) -> some View {
        HStack(spacing: 10) {
            ProtoTile(proto: item.proto, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(item.subtitle).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let c = Theme.hostColor(item.color) { Circle().fill(c).frame(width: 8, height: 8) }
            if selected { Image(systemName: "return").font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 10).frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Theme.accent.opacity(0.16) : .clear))
        .contentShape(Rectangle())
    }
}
