import SwiftUI
import HostDeckCore

/// The redesign palette (design/higgsfield): graphite and white, one teal accent,
/// one colour per protocol. Every colour follows the system light/dark appearance.
enum Theme {
    static let accentNS = dynamicNS(light: 0x0D9488, dark: 0x14B8A6)  // deep enough for white button text
    static let accent = Color(nsColor: accentNS)
    /// Window and pane background behind cards.
    static let canvas = Color(nsColor: dynamicNS(light: 0xF6F8FA, dark: 0x0B0D10))
    /// Cards, rows and fields.
    static let card = Color(nsColor: dynamicNS(light: 0xFFFFFF, dark: 0x161B22))
    static let stroke = Color(nsColor: dynamicNS(light: 0xE2E8F0, dark: 0x262D36))
    static let terminalBG = dynamicNS(light: 0xFFFFFF, dark: 0x0B0D10)
    static let terminalFG = dynamicNS(light: 0x1F2933, dark: 0xE6EDF3)

    static func color(_ p: Proto) -> Color {
        switch p {
        case .ssh: accent
        case .rdp: Color(nsColor: dynamicNS(light: 0x2563EB, dark: 0x60A5FA))
        case .vnc: Color(nsColor: dynamicNS(light: 0xD97706, dark: 0xFBBF24))
        case .sftp: Color(nsColor: dynamicNS(light: 0x7C3AED, dark: 0xA78BFA))
        }
    }

    static func symbol(_ p: Proto) -> String {
        switch p {
        case .ssh: "terminal"
        case .rdp: "display"
        case .vnc: "cursorarrow.rays"
        case .sftp: "folder"
        }
    }

    /// Stable colour for a user's initial, so the same user looks the same everywhere.
    static func avatar(_ name: String) -> Color {
        let palette: [Color] = [color(.ssh), color(.rdp), color(.vnc), color(.sftp), .pink, .green]
        let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palette[sum % palette.count]
    }

    static func dynamicNS(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { ap in
            let hex = ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
    }
}

/// System, Light or Dark, chosen in the View menu.
enum Appearance: String, CaseIterable, Identifiable {
    case system = "System", light = "Light", dark = "Dark"
    var id: String { rawValue }
    var scheme: ColorScheme? { self == .light ? .light : self == .dark ? .dark : nil }
    var nsAppearance: NSAppearance? {
        switch self { case .system: nil; case .light: NSAppearance(named: .aqua); case .dark: NSAppearance(named: .darkAqua) }
    }
}

/// Round initial for a user, as in the mockups.
struct Avatar: View {
    let name: String
    var size: CGFloat = 22
    var body: some View {
        let c = Theme.avatar(name)
        Text(name.isEmpty ? "?" : String(name.prefix(1)).uppercased())
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(c)
            .frame(width: size, height: size)
            .background(Circle().fill(c.opacity(0.16)))
    }
}

/// Protocol icon in a rounded tile.
struct ProtoTile: View {
    let proto: Proto
    var size: CGFloat = 38
    var body: some View {
        Image(systemName: Theme.symbol(proto))
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(Theme.color(proto))
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.26).fill(Theme.color(proto).opacity(0.13)))
    }
}

/// Small coloured protocol pill: "SSH", "RDP"…
struct ProtoBadge: View {
    let proto: Proto
    var body: some View {
        Text(proto.rawValue)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(Theme.color(proto))
            .padding(.horizontal, 7).padding(.vertical, 2.5)
            .background(Capsule().fill(Theme.color(proto).opacity(0.14)))
    }
}

/// White/graphite card with a hairline border.
struct CardBackground: ViewModifier {
    var selected = false
    func body(content: Content) -> some View {
        content.background(
            RoundedRectangle(cornerRadius: 10)
                .fill(selected ? Theme.accent.opacity(0.08) : Theme.card)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? Theme.accent : Theme.stroke, lineWidth: selected ? 1.5 : 1))
        )
    }
}
extension View {
    func card(selected: Bool = false) -> some View { modifier(CardBackground(selected: selected)) }
}

extension Theme {
    static func hostColor(_ c: HostColor) -> Color {
        switch c {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .teal: accent
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .gray: .gray
        }
    }
    static func hostColor(_ name: String?) -> Color? { name.flatMap(HostColor.init(rawValue:)).map { hostColor($0) } }
}

/// Small grey pill with a tag's name.
struct TagChip: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 10.5, weight: .medium)).lineLimit(1)
            .padding(.horizontal, 6).padding(.vertical, 1.5)
            .foregroundStyle(.secondary)
            .background(Capsule().fill(Color.secondary.opacity(0.12)))
    }
}

/// Green = the host answered the last check, grey = it didn't. Nothing until the first check is back.
struct StatusDot: View {
    let up: Bool?
    var size: CGFloat = 9
    var body: some View {
        if let up {
            Circle().fill(up ? Color.green : Color.gray.opacity(0.6))
                .frame(width: size, height: size)
                .overlay(Circle().stroke(Theme.card, lineWidth: 2))
                .help(up ? "Online: the host answered just now" : "Offline: the host didn't answer")
                .accessibilityLabel(up ? "Online" : "Offline")
        }
    }
}
