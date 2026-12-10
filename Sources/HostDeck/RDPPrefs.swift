import AppKit
import RDPBridge

/// Remote Desktop choices from Settings, stored in UserDefaults. They apply to new connections.
enum RDPPrefs {
    /// Window-fitting size, or a fixed Windows resolution.
    static let resolutions = ["fit", "1280x720", "1440x900", "1600x900", "1920x1080", "2560x1440"]

    static let defaults: [String: Any] = [
        "rdpRetina": false,
        "rdpResolution": "fit",
        "rdpScale": 0,          // 0 = automatic (200 % with a Retina picture, else 100 %)
        "rdpColorDepth": 32,
        "rdpSound": 0,          // 0 = this Mac, 1 = remote PC, 2 = off
        "rdpClipboard": true,
        "rdpWallpaper": false,
        "rdpFontSmoothing": true,
        "rdpAnimations": false,
        "rdpThemes": true,
        "rdpWindowDrag": false,
        "rdpComposition": true,
        "rdpAdmin": false,
        "rdpSharePath": "",
        "rdpAutoReconnect": true,
    ]

    static func register() { UserDefaults.standard.register(defaults: defaults) }

    private static var d: UserDefaults { .standard }
    static var retina: Bool { d.bool(forKey: "rdpRetina") }
    static var clipboard: Bool { d.bool(forKey: "rdpClipboard") }

    /// Fixed pixel size, or nil to follow the window.
    static var fixedSize: (w: Int, h: Int)? {
        let parts = (d.string(forKey: "rdpResolution") ?? "fit").split(separator: "x").compactMap { Int($0) }
        return parts.count == 2 ? (parts[0], parts[1]) : nil
    }

    /// Windows text/UI size in percent for a picture drawn at `pixelScale` (1 or 2).
    static func scalePercent(pixelScale: CGFloat) -> Int32 {
        let chosen = d.integer(forKey: "rdpScale")
        return Int32(chosen > 0 ? chosen : Int(pixelScale * 100))
    }

    /// Calls `body` with the C options; the strings stay valid only during the call.
    static func withOptions<T>(_ body: (UnsafePointer<rdpb_options>) -> T) -> T {
        let share = d.string(forKey: "rdpSharePath") ?? ""
        return share.withCString { path in
            "Mac".withCString { name in
                var o = rdpb_options()
                o.color_depth = Int32(d.integer(forKey: "rdpColorDepth"))
                o.sound = Int32(d.integer(forKey: "rdpSound"))
                o.clipboard = clipboard ? 1 : 0
                o.wallpaper = d.bool(forKey: "rdpWallpaper") ? 1 : 0
                o.font_smoothing = d.bool(forKey: "rdpFontSmoothing") ? 1 : 0
                o.animations = d.bool(forKey: "rdpAnimations") ? 1 : 0
                o.themes = d.bool(forKey: "rdpThemes") ? 1 : 0
                o.window_drag = d.bool(forKey: "rdpWindowDrag") ? 1 : 0
                o.composition = d.bool(forKey: "rdpComposition") ? 1 : 0
                o.admin_session = d.bool(forKey: "rdpAdmin") ? 1 : 0
                o.share_path = share.isEmpty ? nil : path
                o.share_name = name
                o.auto_reconnect = d.bool(forKey: "rdpAutoReconnect") ? 1 : 0
                return withUnsafePointer(to: &o) { body($0) }
            }
        }
    }
}
