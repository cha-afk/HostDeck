import AppKit
import RDPBridge

/// One embedded RDP session. Frames arrive on FreeRDP's thread and are shown as the layer's contents.
final class RDPSessionView: NSView {
    /// FreeRDP error code (0 = closed normally) and its message.
    var onEnded: ((UInt32, String?) -> Void)?
    fileprivate var session: OpaquePointer?
    private var remoteSize = CGSize(width: 1, height: 1)
    private var buttonsDown: UInt16 = 0
    /// Mac key codes sent as pressed; released if focus leaves before their key-up arrives (e.g. after ⌘-Tab).
    private var keysDown = Set<UInt16>()
    private var resignObserver: NSObjectProtocol?
    private var becomeKeyObserver: NSObjectProtocol?
    private var lastPoint: (UInt16, UInt16) = (0, 0)
    /// Set before stopping so a pending certificate question is answered "no" instead of waiting on the main thread.
    fileprivate var closing = false
    private var resizeWork: DispatchWorkItem?
    private var clipTimer: Timer?
    /// Pasteboard change count already sent to (or received from) the remote PC.
    private var clipSeen = -1
    /// "Reconnecting…" banner over the last picture while the network is back being tried.
    private let banner: NSTextField = {
        let f = NSTextField(labelWithString: "")
        f.font = .systemFont(ofSize: 13, weight: .semibold)
        f.textColor = .white
        f.alignment = .center
        f.wantsLayer = true
        f.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.7).cgColor
        f.layer?.cornerRadius = 8
        f.isHidden = true
        return f
    }()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.contentsGravity = .resizeAspect
        layer?.magnificationFilter = .linear
        addSubview(banner)
    }

    override func layout() {
        super.layout()
        banner.sizeToFit()
        let w = banner.frame.width + 32, h: CGFloat = 32
        banner.frame = NSRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
    }

    /// Windows keys a Mac keyboard can't type (Ctrl+Alt+Del, Windows key, …), as RDPB_SC_* scancodes.
    func sendKeys(_ keys: [Int32]) {
        guard let s = session else { return }
        let codes = keys.map { UInt32($0) }
        codes.withUnsafeBufferPointer { rdpb_send_keys(s, $0.baseAddress, Int32($0.count)) }
        window?.makeFirstResponder(self)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func start(host: String, port: Int, username: String, domain: String, password: String, size: CGSize) -> Bool {
        var cb = rdpb_callbacks()
        cb.user = Unmanaged.passUnretained(self).toOpaque()
        cb.frame = { user, pixels, w, h, stride in
            guard let user else { return }
            let view = Unmanaged<RDPSessionView>.fromOpaque(user).takeUnretainedValue()
            // The bridge sends no new frame until this one is shown, so a slow redraw never builds a backlog.
            let done = { DispatchQueue.main.async { if let s = view.session { rdpb_frame_done(s) } } }
            guard let pixels, w > 0, h > 0 else { return done() }
            // shortcut: copies the whole frame on every paint; upgrade to dirty-rect updates if CPU use is high on big screens.
            guard let data = CFDataCreate(nil, pixels, Int(stride) * Int(h)),
                  let provider = CGDataProvider(data: data),
                  let image = CGImage(width: Int(w), height: Int(h), bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Int(stride),
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                                      provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
            else { return done() }
            DispatchQueue.main.async {
                view.remoteSize = CGSize(width: Int(w), height: Int(h))
                view.layer?.contents = image
                if let s = view.session { rdpb_frame_done(s) }
            }
        }
        cb.verify_cert = { user, host, port, commonName, subject, fingerprint, changed in
            guard let user else { return 0 }
            let view = Unmanaged<RDPSessionView>.fromOpaque(user).takeUnretainedValue()
            let info = CertInfo(host: host.map { String(cString: $0) } ?? "?", port: Int(port),
                                name: commonName.map { String(cString: $0) } ?? "",
                                fingerprint: fingerprint.map { String(cString: $0) } ?? "", changed: changed != 0)
            return view.askTrust(info)
        }
        cb.clipboard = { user, utf8 in
            guard let user, let utf8 else { return }
            let view = Unmanaged<RDPSessionView>.fromOpaque(user).takeUnretainedValue()
            let text = String(cString: utf8).replacingOccurrences(of: "\r\n", with: "\n")
            DispatchQueue.main.async {
                guard !view.closing else { return }
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(text, forType: .string)
                view.clipSeen = pb.changeCount  // don't offer it straight back
            }
        }
        cb.reconnecting = { user, attempt in
            guard let user else { return }
            let view = Unmanaged<RDPSessionView>.fromOpaque(user).takeUnretainedValue()
            DispatchQueue.main.async {
                view.banner.stringValue = attempt == 0 ? "" : "Connection lost. Reconnecting… (try \(attempt) of 5)"
                view.banner.isHidden = attempt == 0
                view.needsLayout = true
            }
        }
        cb.ended = { user, error, message in
            guard let user else { return }
            let view = Unmanaged<RDPSessionView>.fromOpaque(user).takeUnretainedValue()
            let text = error == 0 ? nil : (message.map { String(cString: $0) } ?? "Error \(error)")
            DispatchQueue.main.async { view.onEnded?(error, text) }
        }
        // Retina on: real pixels for a sharp picture, Windows scales its UI to match. Off: a quarter of the
        // pixels to encode, send and draw, so it feels quicker; the Mac scales the picture up.
        let scale = RDPPrefs.retina ? (NSApp.keyWindow?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1) : 1
        let fixed = RDPPrefs.fixedSize
        let w = Int32(max(640, min(8192, fixed?.w ?? Int(size.width * scale)))) & ~1
        let h = Int32(max(480, min(8192, fixed?.h ?? Int(size.height * scale)))) & ~1
        session = RDPPrefs.withOptions { rdpb_start(host, Int32(port), username, domain, password, w, h,
                                                    RDPPrefs.scalePercent(pixelScale: scale), $0, cb) }
        guard session != nil else { return false }
        followsWindow = fixed == nil
        guard RDPPrefs.clipboard else { return true }
        // shortcut: polls the pasteboard each second (macOS has no change notification); fine for text.
        clipTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncClipboard() }
        }
        syncClipboard()
        return true
    }

    /// Offer new Mac clipboard text to the remote PC.
    private func syncClipboard() {
        let pb = NSPasteboard.general
        // No timer = clipboard sharing is off in Settings.
        guard let s = session, clipTimer != nil, pb.changeCount != clipSeen else { return }
        clipSeen = pb.changeCount
        // Password managers mark secrets as concealed; never offer those to remote PCs.
        let concealed = pb.types?.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) ?? false
        let text = concealed ? nil : pb.string(forType: .string)?
            .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
        rdpb_set_clipboard(s, text)
    }

    /// Ask the remote PC to match the view size once the user stops resizing.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        scheduleResize()
    }

    /// Moving to a screen with a different scale (Retina ↔ external display) changes the pixel size.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        scheduleResize()
    }

    private func scheduleResize() {
        resizeWork?.cancel()
        guard session != nil, followsWindow, bounds.width >= 200, bounds.height >= 200 else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let s = self.session else { return }
            let scale = RDPPrefs.retina ? (self.window?.backingScaleFactor ?? 1) : 1
            rdpb_resize(s, Int32(self.bounds.width * scale), Int32(self.bounds.height * scale), RDPPrefs.scalePercent(pixelScale: scale))
        }
        resizeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    override func becomeFirstResponder() -> Bool {
        syncClipboard()  // so a paste right after switching here uses the newest text
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        releaseAll()
        return super.resignFirstResponder()
    }

    /// Tell the remote PC every held key and button went up.
    private func releaseAll() {
        guard let s = session else { keysDown.removeAll(); buttonsDown = 0; return }
        keysDown.forEach { rdpb_key(s, 0, $0) }
        keysDown.removeAll()
        for b in [RDPB_PTR_BUTTON1, RDPB_PTR_BUTTON2, RDPB_PTR_BUTTON3] where buttonsDown & UInt16(b) != 0 {
            rdpb_mouse(s, UInt16(b), lastPoint.0, lastPoint.1)
        }
        buttonsDown = 0
    }

    /// False with a fixed resolution from Settings: the picture is scaled, Windows isn't resized.
    private var followsWindow = true

    func stop() {
        closing = true
        clipTimer?.invalidate(); clipTimer = nil
        resizeWork?.cancel(); resizeWork = nil
        removeWindowObservers()
        if let s = session { session = nil; rdpb_stop(s) }
    }

    private func removeWindowObservers() {
        for o in [resignObserver, becomeKeyObserver].compactMap({ $0 }) { NotificationCenter.default.removeObserver(o) }
        resignObserver = nil; becomeKeyObserver = nil
    }

    deinit { stop() }

    // MARK: certificate

    private struct CertInfo { let host: String; let port: Int; let name: String; let fingerprint: String; let changed: Bool }

    /// Runs on FreeRDP's thread; asks on the main thread and waits.
    private func askTrust(_ c: CertInfo) -> Int32 {
        let done = DispatchSemaphore(value: 0)
        var answer: Int32 = 0
        DispatchQueue.main.async { [weak self] in
            defer { done.signal() }
            guard let self, !self.closing else { return }
            let a = NSAlert()
            a.alertStyle = c.changed ? .critical : .warning
            a.messageText = c.changed ? "The certificate of \(c.host) has CHANGED" : "Trust \(c.host)?"
            a.informativeText = (c.changed
                ? "This can mean someone is intercepting the connection. Only continue if you know the server was changed.\n\n"
                : "The server's certificate is not signed by an authority this Mac trusts. That is normal for most Windows PCs.\n\n")
                + "Name: \(c.name)\nFingerprint: \(c.fingerprint)"
            a.addButton(withTitle: c.changed ? "Cancel" : "Trust and remember")
            a.addButton(withTitle: c.changed ? "Trust new certificate" : "Trust once")
            a.addButton(withTitle: c.changed ? "Trust once" : "Cancel")
            let r = a.runModal()
            if c.changed { answer = r == .alertSecondButtonReturn ? 1 : r == .alertThirdButtonReturn ? 2 : 0 }
            else { answer = r == .alertFirstButtonReturn ? 1 : r == .alertSecondButtonReturn ? 2 : 0 }
        }
        // Wait without blocking a closing session forever.
        while done.wait(timeout: .now() + 0.2) == .timedOut { if closing { return 0 } }
        return answer
    }

    // MARK: input

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeWindowObservers()
        if let w = window {
            resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.releaseAll() }
            }
            becomeKeyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.syncClipboard() }
            }
        } else {
            releaseAll()  // tab switched away
        }
        window?.acceptsMouseMovedEvents = true
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    /// The remote picture is aspect-fitted in the view; map a view point to remote pixels.
    private func remotePoint(_ e: NSEvent) -> (UInt16, UInt16)? {
        let p = convert(e.locationInWindow, from: nil)
        let scale = min(bounds.width / remoteSize.width, bounds.height / remoteSize.height)
        guard scale > 0 else { return nil }
        let ox = (bounds.width - remoteSize.width * scale) / 2, oy = (bounds.height - remoteSize.height * scale) / 2
        let x = (p.x - ox) / scale, y = remoteSize.height - (p.y - oy) / scale  // AppKit y grows upward
        let cx = max(0, min(remoteSize.width - 1, x)), cy = max(0, min(remoteSize.height - 1, y))
        return (UInt16(cx), UInt16(cy))
    }

    private func pointer(_ flags: Int, _ e: NSEvent) {
        guard let s = session, let (x, y) = remotePoint(e) else { return }
        lastPoint = (x, y)
        rdpb_mouse(s, UInt16(flags), x, y)
    }

    private func button(_ e: NSEvent) -> Int {
        switch e.type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
            // Control-click is a right click on the Mac
            e.modifierFlags.contains(.control) ? Int(RDPB_PTR_BUTTON2) : Int(RDPB_PTR_BUTTON1)
        case .rightMouseDown, .rightMouseUp, .rightMouseDragged: Int(RDPB_PTR_BUTTON2)
        default: Int(RDPB_PTR_BUTTON3)
        }
    }

    override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self); press(e) }
    override func rightMouseDown(with e: NSEvent) { press(e) }
    override func otherMouseDown(with e: NSEvent) { press(e) }
    override func mouseUp(with e: NSEvent) { release(e) }
    override func rightMouseUp(with e: NSEvent) { release(e) }
    override func otherMouseUp(with e: NSEvent) { release(e) }
    override func mouseMoved(with e: NSEvent) { pointer(Int(RDPB_PTR_MOVE), e) }
    override func mouseDragged(with e: NSEvent) { pointer(Int(RDPB_PTR_MOVE), e) }
    override func rightMouseDragged(with e: NSEvent) { pointer(Int(RDPB_PTR_MOVE), e) }
    override func otherMouseDragged(with e: NSEvent) { pointer(Int(RDPB_PTR_MOVE), e) }

    private func press(_ e: NSEvent) {
        let b = button(e)
        buttonsDown |= UInt16(b)
        pointer(b | Int(RDPB_PTR_DOWN), e)
    }
    private func release(_ e: NSEvent) {
        // Release what was pressed, even if Control changed in between.
        let b = button(e)
        let pressed = buttonsDown & UInt16(b) != 0 ? b : Int(buttonsDown & UInt16(RDPB_PTR_BUTTON1 | RDPB_PTR_BUTTON2))
        buttonsDown &= ~UInt16(pressed)
        if pressed != 0 { pointer(pressed, e) }
    }

    override func scrollWheel(with e: NSEvent) {
        guard e.phase != .ended else { return }
        let dy = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY * 4 : e.scrollingDeltaY * 120
        let dx = e.hasPreciseScrollingDeltas ? e.scrollingDeltaX * 4 : e.scrollingDeltaX * 120
        func send(_ delta: CGFloat, _ base: UInt16) {
            let v = Int(max(-255, min(255, delta.rounded())))
            guard v != 0 else { return }
            // RDP: 9-bit two's complement, sign in WHEEL_NEGATIVE; horizontal goes the other way
            let flags = Int(base) | (v < 0 ? Int(RDPB_PTR_WHEEL_NEGATIVE) | ((256 + v) & 0xFF) : v & 0xFF)
            pointer(flags, e)
        }
        send(dy, UInt16(RDPB_PTR_WHEEL))
        send(-dx, UInt16(RDPB_PTR_HWHEEL))
    }

    override func keyDown(with e: NSEvent) {
        guard let s = session else { return }
        if rdpb_scancode_for_mac_keycode(e.keyCode) != 0 {
            rdpb_key(s, 1, e.keyCode)
            keysDown.insert(e.keyCode)
        } else if let u = e.characters?.utf16 {
            u.forEach { rdpb_unicode(s, 1, $0); rdpb_unicode(s, 0, $0) }
        }
    }

    override func keyUp(with e: NSEvent) {
        guard let s = session, rdpb_scancode_for_mac_keycode(e.keyCode) != 0 else { return }
        rdpb_key(s, 0, e.keyCode)
        keysDown.remove(e.keyCode)
    }

    override func flagsChanged(with e: NSEvent) {
        guard let s = session else { return }
        let flag: NSEvent.ModifierFlags? = switch e.keyCode {
        case 56, 60: .shift
        case 59, 62: .control
        case 58, 61: .option
        case 55, 54: .command
        case 57: .capsLock
        default: nil
        }
        guard let flag else { return }
        if flag == .capsLock {  // Caps Lock only reports a change; press and release it
            rdpb_key(s, 1, e.keyCode); rdpb_key(s, 0, e.keyCode)
        } else {
            let down = e.modifierFlags.contains(flag)
            rdpb_key(s, down ? 1 : 0, e.keyCode)
            if down { keysDown.insert(e.keyCode) } else { keysDown.remove(e.keyCode) }
        }
    }
}
