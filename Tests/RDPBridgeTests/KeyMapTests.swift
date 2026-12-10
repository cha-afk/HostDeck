import Testing
import RDPBridge

struct KeyMapTests {
    // Mac key codes (NSEvent.keyCode) → RDP scancodes; extended keys carry 0x100.
    @Test func macKeysMapToScancodes() {
        #expect(rdpb_scancode_for_mac_keycode(0) == 0x1E)    // A
        #expect(rdpb_scancode_for_mac_keycode(1) == 0x1F)    // S
        #expect(rdpb_scancode_for_mac_keycode(36) == 0x1C)   // Return
        #expect(rdpb_scancode_for_mac_keycode(49) == 0x39)   // Space
        #expect(rdpb_scancode_for_mac_keycode(53) == 0x01)   // Escape
        #expect(rdpb_scancode_for_mac_keycode(56) == 0x2A)   // Left Shift
        #expect(rdpb_scancode_for_mac_keycode(123) == 0x14B) // Left arrow
        #expect(rdpb_scancode_for_mac_keycode(126) == 0x148) // Up arrow
        #expect(rdpb_scancode_for_mac_keycode(48) == 0x0F)   // Tab
        #expect(rdpb_scancode_for_mac_keycode(51) == 0x0E)   // Delete = Backspace
        #expect(rdpb_scancode_for_mac_keycode(117) == 0x153) // Forward delete
        #expect(rdpb_scancode_for_mac_keycode(59) == 0x1D)   // Left Control
        #expect(rdpb_scancode_for_mac_keycode(58) == 0x38)   // Left Option = Alt
        #expect(rdpb_scancode_for_mac_keycode(55) == 0x15B)  // Left Command = Windows key
    }
}

import Foundation

/// Collects the end of a connection; callbacks arrive on FreeRDP's thread.
final class EndBox: @unchecked Sendable {
    let done = DispatchSemaphore(value: 0)
    var error: UInt32 = 0
}

struct LifecycleTests {
    @Test func refusedConnectionEndsWithErrorAndStops() {
        let box = EndBox()
        var cb = rdpb_callbacks()
        cb.user = Unmanaged.passUnretained(box).toOpaque()
        cb.ended = { user, error, _ in
            let b = Unmanaged<EndBox>.fromOpaque(user!).takeUnretainedValue()
            b.error = error
            b.done.signal()
        }
        cb.verify_cert = { _, _, _, _, _, _, _ in 0 }
        let s = rdpb_start("127.0.0.1", 1, "nobody", "", "x", 800, 600, 100, nil, cb)
        #expect(s != nil)
        #expect(box.done.wait(timeout: .now() + 20) == .success)
        #expect(box.error != 0)
        rdpb_stop(s)
    }

    @Test func stopWhileConnectingDoesNotHang() {
        var cb = rdpb_callbacks()
        cb.verify_cert = { _, _, _, _, _, _, _ in 0 }
        // TEST-NET address: packets go nowhere, so this stays "connecting" until stopped.
        let s = rdpb_start("192.0.2.1", 3389, "nobody", "", "x", 800, 600, 100, nil, cb)
        #expect(s != nil)
        Thread.sleep(forTimeInterval: 0.5)
        let started = Date()
        rdpb_stop(s)
        #expect(Date().timeIntervalSince(started) < 15)
    }
}

/// Runs only with HOSTDECK_RDP_TEST_PORT set (e.g. FreeRDP's sample server on localhost).
final class FrameBox: @unchecked Sendable {
    let gotFrame = DispatchSemaphore(value: 0)
    let ended = DispatchSemaphore(value: 0)
    let gotClip = DispatchSemaphore(value: 0)
    var clip = ""
    var frames = 0
    let gotSecond = DispatchSemaphore(value: 0)
    let backOnline = DispatchSemaphore(value: 0)
    var attempts = 0
    var width: Int32 = 0, height: Int32 = 0, certAsked = false, certHost = "", error: UInt32 = 0, message = ""
}

struct LiveServerTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HOSTDECK_RDP_TEST_PORT"] != nil))
    func connectsAndReceivesAFrame() throws {
        let port = Int32(ProcessInfo.processInfo.environment["HOSTDECK_RDP_TEST_PORT"]!)!
        let box = FrameBox()
        var cb = rdpb_callbacks()
        cb.user = Unmanaged.passUnretained(box).toOpaque()
        cb.frame = { user, _, w, h, _ in
            let b = Unmanaged<FrameBox>.fromOpaque(user!).takeUnretainedValue()
            b.frames += 1
            if b.width == 0 { b.width = w; b.height = h; b.gotFrame.signal() } else { b.gotSecond.signal() }
        }
        cb.verify_cert = { user, host, _, _, _, _, _ in
            let b = Unmanaged<FrameBox>.fromOpaque(user!).takeUnretainedValue()
            b.certAsked = true
            b.certHost = host.map { String(cString: $0) } ?? ""
            return 2  // trust once; don't write to ~/.config/freerdp
        }
        cb.ended = { user, error, message in
            let b = Unmanaged<FrameBox>.fromOpaque(user!).takeUnretainedValue()
            b.error = error; b.message = message.map { String(cString: $0) } ?? ""
            b.ended.signal()
        }
        cb.reconnecting = { user, attempt in
            let b = Unmanaged<FrameBox>.fromOpaque(user!).takeUnretainedValue()
            if attempt > 0 { b.attempts = Int(attempt) } else { b.backOnline.signal() }
        }
        cb.clipboard = { user, utf8 in
            let b = Unmanaged<FrameBox>.fromOpaque(user!).takeUnretainedValue()
            b.clip = String(cString: utf8!); b.gotClip.signal()
        }
        // Called outside #require: inside the macro the temporary C string is freed before FreeRDP copies it.
        // Non-default options, including a shared folder, so the Settings path is exercised too.
        let started = NSTemporaryDirectory().withCString { share in
            "Mac".withCString { name in
                var o = rdpb_options(color_depth: 24, sound: 2, clipboard: 1, wallpaper: 1, font_smoothing: 1,
                                     animations: 0, themes: 1, window_drag: 0, composition: 0, admin_session: 0,
                                     share_path: share, share_name: name, auto_reconnect: 1)
                return rdpb_start("127.0.0.1", port, "test", "", "test", 2048, 1536, 200, &o, cb)
            }
        }
        let s = try #require(started)
        rdpb_set_clipboard(s, "hello\r\nMac ✓")  // the test server logs what it receives
        let got = box.gotFrame.wait(timeout: .now() + 30) == .success
        #expect(got, "no frame; ended with error \(box.error) \(box.message)")
        #expect(box.certAsked)
        #expect(box.certHost == "127.0.0.1")
        if got { #expect(box.width > 0 && box.height > 0) }
        // send some input while connected; must not crash
        rdpb_mouse(s, UInt16(RDPB_PTR_MOVE), 10, 10)
        rdpb_key(s, 1, 0); rdpb_key(s, 0, 0)
        let cad: [UInt32] = [UInt32(RDPB_SC_LCTRL), UInt32(RDPB_SC_LALT), UInt32(RDPB_SC_DELETE)]
        cad.withUnsafeBufferPointer { rdpb_send_keys(s, $0.baseAddress, 3) }
        // A server with a clipboard channel (the patched test server) offers text on connect.
        if ProcessInfo.processInfo.environment["HOSTDECK_RDP_TEST_CLIPBOARD"] != nil {
            #expect(box.gotClip.wait(timeout: .now() + 10) == .success, "no clipboard text from the server")
            #expect(box.clip == "Grüße from server ✓\r\nline2")
        }
        // No new frame comes until the app says it showed the last one; then the held-back one comes at once.
        let before = box.frames
        Thread.sleep(forTimeInterval: 1)
        #expect(box.frames == before, "frames kept coming before rdpb_frame_done")
        rdpb_frame_done(s)
        rdpb_resize(s, 2561, 1441, 200)  // the server should log 2560x1441 at scale 200, device 180
        #expect(box.gotSecond.wait(timeout: .now() + 10) == .success, "no frame after rdpb_frame_done")
        Thread.sleep(forTimeInterval: 1)  // let the connection thread send the resize
        // With HOSTDECK_RDP_TEST_RECONNECT set, a script restarts the server now; the session must come back by itself.
        if ProcessInfo.processInfo.environment["HOSTDECK_RDP_TEST_RECONNECT"] != nil {
            FileManager.default.createFile(atPath: NSTemporaryDirectory() + "hostdeck-reconnect-ready", contents: nil)
            #expect(box.backOnline.wait(timeout: .now() + 60) == .success, "did not reconnect; ended \(box.error) \(box.message)")
            #expect(box.attempts >= 1)
        }
        rdpb_stop(s)
    }
}
