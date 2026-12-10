import SwiftUI

/// HostDeck → About HostDeck & Credits: who made it and the open-source parts it is built on.
struct AboutView: View {
    static let windowID = "about"
    private static let github = URL(string: "https://github.com/cha-afk")!
    private static let parts: [(name: String, what: String, url: String)] = [
        ("FreeRDP", "Remote Desktop engine", "https://www.freerdp.com"),
        ("SwiftTerm", "Terminal for SSH", "https://github.com/migueldeicaza/SwiftTerm"),
        ("OpenSSL", "Encryption", "https://www.openssl.org"),
        ("Jansson", "JSON for FreeRDP", "https://github.com/akheron/jansson"),
    ]
    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 92, height: 92)
                    .shadow(color: Theme.accent.opacity(0.35), radius: 18, y: 6)
                Text("HostDeck").font(.system(size: 26, weight: .bold))
                Text("Version \(version)").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(Capsule().fill(Color.secondary.opacity(0.12)))
                Text("Many users on one host, one click.").font(.callout).foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
            .padding(.top, 30).padding(.bottom, 24)

            VStack(alignment: .leading, spacing: 16) {
                section("Made by") {
                    Link(destination: Self.github) {
                        HStack(spacing: 12) {
                            GitHubMark().frame(width: 30, height: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("cha-afk").font(.system(size: 14, weight: .semibold)).foregroundStyle(.primary)
                                Text("github.com/cha-afk").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("View profile").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                            Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                        }
                        .padding(12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .card()
                }

                section("Built with") {
                    VStack(spacing: 0) {
                        ForEach(Array(Self.parts.enumerated()), id: \.offset) { i, p in
                            if i > 0 { Divider().padding(.leading, 12) }
                            Link(destination: URL(string: p.url)!) {
                                HStack {
                                    Text(p.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
                                    Spacer()
                                    Text(p.what).font(.callout).foregroundStyle(.secondary)
                                    Image(systemName: "arrow.up.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 12).frame(height: 36)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .card()
                }
            }
            .padding(.horizontal, 24)

            if let file = Bundle.main.url(forResource: "Acknowledgements", withExtension: "txt") {
                Button("Open-source licences") { NSWorkspace.shared.open(file) }
                    .buttonStyle(.link).font(.caption)
                    .padding(.top, 16)
            }
            Spacer().frame(height: 20)
        }
        .frame(width: 400)
        .background(Theme.canvas)
        .tint(Theme.accent)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
            content()
        }
    }
}

/// GitHub's mark in the text colour (works in light and dark). Falls back to a person icon where SVG can't load.
private struct GitHubMark: View {
    private static let image: NSImage? = {
        let svg = ##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16"><path fill="#000" d="M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27.68 0 1.36.09 2 .27 1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.013 8.013 0 0016 8c0-4.42-3.58-8-8-8z"/></svg>"##
        let img = NSImage(data: Data(svg.utf8))
        img?.isTemplate = true
        return img
    }()

    var body: some View {
        if let img = Self.image {
            Image(nsImage: img).resizable().renderingMode(.template).foregroundStyle(.primary)
        } else {
            Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.secondary)
        }
    }
}

/// Opens the About window (the openWindow action needs a view).
struct AboutButton<Label: View>: View {
    @Environment(\.openWindow) private var openWindow
    @ViewBuilder var label: Label
    var body: some View {
        Button { openWindow(id: AboutView.windowID) } label: { label }
    }
}
