import SwiftUI

/// HostDeck → Settings… (⌘,). Values live in UserDefaults (defaults in RDPPrefs); HostDeckApp applies the
/// appearance, RDP choices are read when a connection starts.
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
            DisplaySettings().tabItem { Label("Display", systemImage: "display") }
            ExperienceSettings().tabItem { Label("Experience", systemImage: "speedometer") }
            DevicesSettings().tabItem { Label("Devices & Sound", systemImage: "speaker.wave.2") }
        }
        .frame(width: 520)
        .tint(Theme.accent)
    }
}

/// Grouped form with the "applies to new connections" note under it.
private struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        Form {
            content
            Section { } footer: {
                Text("Remote Desktop changes apply to new connections.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GeneralSettings: View {
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("rdpAdmin") private var admin = false
    @AppStorage("rdpAutoReconnect") private var reconnect = true
    @AppStorage("lockEnabled") private var lock = false
    @AppStorage("checkOnline") private var checkOnline = true
    var body: some View {
        SettingsPage {
            Section("Look") {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Show which hosts are online", isOn: $checkOnline)
                    .onChange(of: checkOnline) { _ in AppModel.shared.refreshStatus() }
            }
            Section {
                Toggle("Require Touch ID or password to open HostDeck", isOn: $lock)
            } header: {
                Text("Privacy")
            } footer: {
                Text("Locks HostDeck when it opens and after 5 minutes in the background. Open sessions keep running behind the lock.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Reconnect automatically if the network drops", isOn: $reconnect)
                Toggle("Connect to the admin (console) session", isOn: $admin)
            } header: {
                Text("Remote Desktop")
            } footer: {
                Text("Reconnecting logs back into the same Windows session, no password needed. The admin session is the one shown on the PC's own screen, like mstsc /admin.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct DisplaySettings: View {
    @AppStorage("rdpResolution") private var resolution = "fit"
    @AppStorage("rdpRetina") private var retina = false
    @AppStorage("rdpScale") private var scale = 0
    @AppStorage("rdpColorDepth") private var depth = 32
    var body: some View {
        SettingsPage {
            Section {
                Picker("Resolution", selection: $resolution) {
                    Text("Fit the window").tag("fit")
                    Divider()
                    ForEach(RDPPrefs.resolutions.dropFirst(), id: \.self) {
                        Text($0.replacingOccurrences(of: "x", with: " × ")).tag($0)
                    }
                }
            } header: {
                Text("Screen size")
            } footer: {
                Text(resolution == "fit"
                     ? "Windows resizes its desktop whenever you resize the window."
                     : "Windows keeps this size; the picture is scaled to fit the window.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Sharp Retina picture", isOn: $retina)
                Picker("Windows text size", selection: $scale) {
                    Text("Automatic").tag(0)
                    Divider()
                    ForEach([100, 125, 150, 175, 200], id: \.self) { Text("\($0) %").tag($0) }
                }
            } header: {
                Text("Sharpness")
            } footer: {
                Text("Retina gives sharper text, but Windows sends 4 times the pixels, so it feels slower.")
                    .foregroundStyle(.secondary)
            }
            Section("Colours") {
                Picker("Colour quality", selection: $depth) {
                    Text("Best (32-bit)").tag(32)
                    Text("High (24-bit)").tag(24)
                    Text("Fastest (16-bit)").tag(16)
                }
            }
        }
    }
}

private struct ExperienceSettings: View {
    @AppStorage("rdpWallpaper") private var wallpaper = false
    @AppStorage("rdpFontSmoothing") private var fonts = true
    @AppStorage("rdpAnimations") private var animations = false
    @AppStorage("rdpThemes") private var themes = true
    @AppStorage("rdpWindowDrag") private var drag = false
    @AppStorage("rdpComposition") private var composition = true

    var body: some View {
        SettingsPage {
            Section("Quick choice") {
                HStack {
                    preset("Fastest", "hare") { set(false, false, false, false, false, false) }
                    preset("Balanced", "scalemass") { set(false, true, false, true, false, true) }
                    preset("Best looking", "sparkles") { set(true, true, true, true, true, true) }
                }
            }
            Section("Windows visual effects") {
                Toggle("Desktop wallpaper", isOn: $wallpaper)
                Toggle("Smooth fonts (ClearType)", isOn: $fonts)
                Toggle("Menu and window animations", isOn: $animations)
                Toggle("Visual styles (themes)", isOn: $themes)
                Toggle("Show window contents while dragging", isOn: $drag)
                Toggle("Transparency and shadows", isOn: $composition)
            }
        }
    }

    private func set(_ w: Bool, _ f: Bool, _ a: Bool, _ t: Bool, _ d: Bool, _ c: Bool) {
        wallpaper = w; fonts = f; animations = a; themes = t; drag = d; composition = c
    }

    private func preset(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: icon).frame(maxWidth: .infinity) }
            .controlSize(.large)
    }
}

private struct DevicesSettings: View {
    @AppStorage("rdpSound") private var sound = 0
    @AppStorage("rdpClipboard") private var clipboard = true
    @AppStorage("rdpSharePath") private var sharePath = ""

    var body: some View {
        SettingsPage {
            Section("Sound") {
                Picker("Remote sound", selection: $sound) {
                    Text("Play on this Mac").tag(0)
                    Text("Play on the remote PC").tag(1)
                    Text("Don't play").tag(2)
                }
            }
            Section {
                Toggle("Share clipboard text", isOn: $clipboard)
            } header: {
                Text("Clipboard")
            } footer: {
                Text("Copy on one side, paste on the other. Passwords copied from password managers are never sent.")
                    .foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Image(systemName: "folder").foregroundStyle(Theme.accent)
                    Text(sharePath.isEmpty ? "No folder shared" : (sharePath as NSString).abbreviatingWithTildeInPath)
                        .foregroundStyle(sharePath.isEmpty ? .secondary : .primary)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if !sharePath.isEmpty { Button("Stop sharing") { sharePath = "" } }
                    Button("Choose…", action: choose)
                }
            } header: {
                Text("Shared folder")
            } footer: {
                Text("The folder shows up in Windows Explorer as a drive called \u{201C}Mac\u{201D}, so you can copy files both ways.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Share"
        panel.message = "Choose a folder to show in Windows as the \u{201C}Mac\u{201D} drive."
        if panel.runModal() == .OK, let url = panel.url { sharePath = url.path }
    }
}

/// Opens Settings. macOS 14+ only allows it through SettingsLink; 13 needs the old action.
struct SettingsButton<Label: View>: View {
    @ViewBuilder var label: Label
    var body: some View {
        if #available(macOS 14, *) {
            SettingsLink { label }
        } else {
            Button { NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil) } label: { label }
        }
    }
}
