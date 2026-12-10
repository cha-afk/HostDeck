import SwiftUI
import HostDeckCore

struct HostDeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppModel.shared
    @AppStorage("appearance") private var appearance = Appearance.system

    init() { RDPPrefs.register() }

    var body: some Scene {
        WindowGroup("HostDeck") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 980, minHeight: 600)
                .tint(Theme.accent)
                .onAppear { NSApp.appearance = appearance.nsAppearance }
                .onChange(of: appearance) { NSApp.appearance = $0.nsAppearance }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            SidebarCommands()
            CommandGroup(replacing: .appInfo) { AboutButton { Text("About HostDeck & Credits") } }
            CommandGroup(replacing: .help) {
                Button("Acknowledgements") {
                    if let url = Bundle.main.url(forResource: "Acknowledgements", withExtension: "txt") {
                        NSWorkspace.shared.open(url)
                    } else {
                        model.notice = "Acknowledgements are included in the built app (scripts/bundle.sh)."
                    }
                }
            }
            CommandGroup(after: .newItem) {
                Button("Close Session") { if let id = model.activeSession { model.close(id) } }
                    .keyboardShortcut("w", modifiers: [.command, .shift])
                Button(model.split ? "Show One Session" : "Split Sessions on Same RemoteHost") { model.split.toggle() }
                    .keyboardShortcut("d")
                Button(model.broadcast ? "Stop Broadcast Typing" : "Broadcast Typing to Split Panes") { model.broadcast.toggle() }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
            }
        }
        Settings { SettingsView() }
        Window("About HostDeck", id: AboutView.windowID) { AboutView() }
            .windowStyle(.hiddenTitleBar)
            .windowResizability(.contentSize)
            .defaultPosition(.center)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when run as a bare binary (swift run) so the window takes focus.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let n = MainActor.assumeIsolated { AppModel.shared.sessions.filter { !$0.exited }.count }
        guard n > 0 else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Quit HostDeck?"
        alert.informativeText = n == 1 ? "1 session is still connected and will be closed." : "\(n) sessions are still connected and will be closed."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }
}
