import SwiftUI
import HostDeckCore
import RDPBridge

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var lock = AppLock.shared

    var body: some View {
        VStack(spacing: 0) {
            TabStrip()
            Divider()
            if model.activeSession == nil {
                HostsView()
            } else {
                // An empty toolbar keeps the title bar as tall as on the Hosts screen, so the window buttons stay put.
                SessionArea().toolbar { ToolbarItem { Color.clear.frame(width: 1, height: 1) } }
            }
        }
        // The top bar sits in the (hidden) title bar, next to the window buttons.
        .ignoresSafeArea(.container, edges: .top)
        .disabled(lock.locked)
        .accessibilityHidden(lock.locked)
        .overlay(alignment: .top) {
            if model.paletteOpen && !lock.locked {
                ZStack(alignment: .top) {
                    Color.black.opacity(0.18).ignoresSafeArea()
                        .onTapGesture { model.paletteOpen = false }
                    CommandPalette().padding(.top, 70)
                }
            }
        }
        .overlay { if lock.locked { LockScreen(lock: lock).ignoresSafeArea() } }
        .alert("HostDeck", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.notice ?? "") }
    }
}

struct TabStrip: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 6) {
            // Room for the window buttons, plus macOS's own sidebar button on the Hosts screen.
            Color.clear.frame(width: model.activeSession == nil ? 112 : 72)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    tab(title: "Hosts", proto: nil, active: model.activeSession == nil, exited: false) { model.activeSession = nil }
                    ForEach(model.sessions) { s in
                        tab(title: s.title, proto: s.proto, active: model.activeSession == s.id, exited: s.exited) { model.activeSession = s.id }
                            .overlay(alignment: .trailing) {
                                Button { model.close(s.id) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                                    .buttonStyle(.plain).foregroundStyle(.secondary).padding(.trailing, 8)
                                    .accessibilityLabel("Close \(s.title)")
                            }
                    }
                }
            }
            if model.activeSession != nil {
                pill("Split", "rectangle.split.2x1", $model.split)
                    .help("Show every session on this host side by side (⌘D)")
                pill("Broadcast", "dot.radiowaves.left.and.right", $model.broadcast)
                    .disabled(!model.split)
                    .help("Type into all split panes at once (⌘⇧B)")
                if let rdp = model.activeSession.flatMap({ model.view(for: $0) }) as? RDPSessionView {
                    WindowsKeysMenu(view: rdp)
                }
            }
            Button { model.paletteOpen.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 11, weight: .semibold))
                    Text("Search or connect…").font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Text("⌘K").font(.caption2.weight(.medium)).foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 9).frame(minWidth: 170, maxWidth: 240).frame(height: 24)
                .card()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("k")
            .help("Find a host and connect, or type user@host (⌘K)")
            SettingsButton {
                Image(systemName: "gearshape").font(.system(size: 14)).frame(width: 26, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .help("Settings (⌘,)").accessibilityLabel("Settings")
        }
        .padding(.trailing, 10)
        .frame(height: TabStrip.height)
        .background(Theme.canvas)
    }

    /// Matches the hidden title bar, so the window buttons sit centred in it.
    static let height: CGFloat = 38

    /// On/off button in the accent colour (system toggle buttons ignore .tint on macOS).
    private func pill(_ title: String, _ icon: String, _ on: Binding<Bool>) -> some View {
        Button { on.wrappedValue.toggle() } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(on.wrappedValue ? Color.white : Color.primary)
                .padding(.horizontal, 10).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(on.wrappedValue ? Theme.accent : Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(on.wrappedValue ? Theme.accent : Theme.stroke))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on.wrappedValue ? .isSelected : [])
    }

    private func tab(title: String, proto: Proto?, active: Bool, exited: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let proto {
                    Circle().fill(exited ? Color.gray : Theme.color(proto)).frame(width: 7, height: 7)
                    Text(title).font(.system(size: 12, weight: active ? .semibold : .regular, design: .monospaced))
                } else {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 16, height: 16)
                    Text(title).font(.system(size: 12.5, weight: .semibold))
                }
            }
            .padding(.leading, 10).padding(.trailing, proto == nil ? 10 : 26).frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 8).fill(active ? Theme.card : .clear))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? Theme.stroke : .clear))
            .overlay(alignment: .bottom) {
                if active { Capsule().fill(Theme.accent).frame(height: 2).padding(.horizontal, 8) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SessionArea: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 4) {
            ForEach(model.visibleSessions) { s in
                VStack(spacing: 0) {
                    if model.split {
                        HStack(spacing: 8) {
                            Circle().fill(s.exited ? Color.gray : Theme.color(s.proto)).frame(width: 7, height: 7)
                            Text(s.title).font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            ProtoBadge(proto: s.proto)
                            Spacer()
                            if s.exited { Text("ended").font(.caption).foregroundStyle(.secondary) }
                        }
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(Theme.card)
                        .onTapGesture { model.activeSession = s.id }
                    }
                    TerminalPane(view: model.view(for: s.id)).id(s.id)
                }
                .clipShape(RoundedRectangle(cornerRadius: model.split ? 8 : 0))
                .overlay(RoundedRectangle(cornerRadius: model.split ? 8 : 0)
                    .stroke(model.split && (model.broadcast || model.activeSession == s.id) ? Theme.accent : Theme.stroke,
                            lineWidth: model.split ? 1.5 : 0))
            }
        }
        .padding(model.split ? 8 : 0)
        .background(Theme.canvas)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.broadcast && model.split {
                let n = model.visibleSessions.filter { !$0.exited && $0.proto.isTerminal }.count
                HStack {
                    Label("Broadcasting to \(n) sessions: typing goes to every terminal pane", systemImage: "dot.radiowaves.left.and.right")
                        .foregroundStyle(Theme.accent)
                    Spacer()
                }
                .font(.callout.weight(.medium))
                .padding(.horizontal, 14).frame(height: 30)
                .background(Theme.card)
                .overlay(alignment: .top) { Divider() }
            }
        }
    }
}

struct TerminalPane: NSViewRepresentable {
    let view: NSView?
    func makeNSView(context: Context) -> NSView {
        let v: NSView = view ?? NSView()
        DispatchQueue.main.async { v.window?.makeFirstResponder(v) }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Keys a Mac keyboard can't send to Windows, for the RDP tab in front.
struct WindowsKeysMenu: View {
    let view: RDPSessionView
    private typealias K = Int32

    var body: some View {
        Menu {
            key("Ctrl + Alt + Delete", [RDPB_SC_LCTRL, RDPB_SC_LALT, RDPB_SC_DELETE])
            key("Task Manager (Ctrl + Shift + Esc)", [RDPB_SC_LCTRL, RDPB_SC_LSHIFT, RDPB_SC_ESC])
            Divider()
            key("Start menu (Windows key)", [RDPB_SC_LWIN])
            key("Run… (Windows + R)", [RDPB_SC_LWIN, RDPB_SC_R])
            key("File Explorer (Windows + E)", [RDPB_SC_LWIN, RDPB_SC_E])
            key("Lock Windows (Windows + L)", [RDPB_SC_LWIN, RDPB_SC_L])
            Divider()
            key("Switch window (Alt + Tab)", [RDPB_SC_LALT, RDPB_SC_TAB])
            key("Close window (Alt + F4)", [RDPB_SC_LALT, RDPB_SC_F4])
            key("Print Screen", [RDPB_SC_PRINTSCREEN])
        } label: {
            Label("Keys", systemImage: "keyboard")
        }
        .menuStyle(.borderlessButton).fixedSize()
        .padding(.horizontal, 8).frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.stroke))
        .help("Send Ctrl+Alt+Del and other Windows keys")
    }

    private func key(_ title: String, _ codes: [Int]) -> some View {
        Button(title) { view.sendKeys(codes.map { K($0) }) }
    }
}
