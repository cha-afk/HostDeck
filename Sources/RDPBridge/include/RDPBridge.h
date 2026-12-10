#ifndef RDPBRIDGE_H
#define RDPBRIDGE_H
#include <stdint.h>

/// One RDP connection running on its own thread. All callbacks arrive on that thread.
typedef struct rdpb_session rdpb_session;

typedef struct {
    void *user;
    /// A new frame: BGRA pixels, valid only during the call.
    void (*frame)(void *user, const uint8_t *pixels, int width, int height, int stride);
    /// Untrusted or changed server certificate. Return 1 = trust and remember, 2 = trust once, 0 = refuse.
    int (*verify_cert)(void *user, const char *host, int port, const char *common_name,
                       const char *subject, const char *fingerprint, int changed);
    /// Connection finished. error is 0 for a normal disconnect. message may be NULL.
    void (*ended)(void *user, uint32_t error, const char *message);
    /// The remote PC copied text (UTF-8, Windows line endings). May be NULL.
    void (*clipboard)(void *user, const char *utf8);
    /// The network dropped and HostDeck is trying again: attempt 1, 2, …; 0 = back online. May be NULL.
    void (*reconnecting)(void *user, int attempt);
} rdpb_callbacks;

/// Connection choices from Settings. Pass NULL to rdpb_start for the defaults noted here.
typedef struct {
    int color_depth;        /* 32 (default), 24 or 16 */
    int sound;              /* 0 = play on this Mac (default), 1 = play on the remote PC, 2 = off */
    int clipboard;          /* 1 = share text both ways (default) */
    int wallpaper;          /* visual effects, 1 = on. Defaults: wallpaper 0, font_smoothing 1, */
    int font_smoothing;     /* animations 0, themes 1, window_drag 0 (outline only), composition 1 */
    int animations;
    int themes;
    int window_drag;        /* show window contents while dragging */
    int composition;        /* desktop composition (transparency, shadows) */
    int admin_session;      /* 1 = connect to the console / admin session */
    const char *share_path; /* Mac folder shown in Windows as a drive; NULL or "" = none */
    const char *share_name; /* drive name in Windows, e.g. "Mac" */
    int auto_reconnect;     /* 1 = reconnect by itself after a network drop (default) */
} rdpb_options;

/// Starts connecting in the background. Returns NULL only if setup fails.
/// width/height are pixels; scale_percent is how big Windows draws text and UI (100–500).
rdpb_session *rdpb_start(const char *host, int port, const char *username, const char *domain,
                         const char *password, int width, int height, int scale_percent,
                         const rdpb_options *options, rdpb_callbacks callbacks);

/// Same values as FreeRDP's PTR_FLAGS_* (checked at compile time in RDPBridge.c).
enum {
    RDPB_PTR_WHEEL_NEGATIVE = 0x0100,
    RDPB_PTR_WHEEL = 0x0200,
    RDPB_PTR_HWHEEL = 0x0400,
    RDPB_PTR_MOVE = 0x0800,
    RDPB_PTR_BUTTON1 = 0x1000, /* left */
    RDPB_PTR_BUTTON2 = 0x2000, /* right */
    RDPB_PTR_BUTTON3 = 0x4000, /* middle */
    RDPB_PTR_DOWN = 0x8000,
};

/// Pointer input in remote pixels. flags are RDPB_PTR_* values.
void rdpb_mouse(rdpb_session *s, uint16_t flags, uint16_t x, uint16_t y);
/// Mac virtual key code (NSEvent.keyCode), translated to an RDP scancode inside.
void rdpb_key(rdpb_session *s, int down, uint16_t mac_keycode);
/// RDP scancodes for keys a Mac keyboard can't send to Windows (0x100 = extended key).
enum {
    RDPB_SC_ESC = 0x01, RDPB_SC_TAB = 0x0F, RDPB_SC_LCTRL = 0x1D, RDPB_SC_LSHIFT = 0x2A,
    RDPB_SC_LALT = 0x38, RDPB_SC_F4 = 0x3E, RDPB_SC_L = 0x26, RDPB_SC_R = 0x13, RDPB_SC_E = 0x12,
    RDPB_SC_DELETE = 0x153, RDPB_SC_PRINTSCREEN = 0x137, RDPB_SC_LWIN = 0x15B,
};
/// Presses the keys in order, then releases them in reverse: {LCTRL, LALT, DELETE} = Ctrl+Alt+Del.
void rdpb_send_keys(rdpb_session *s, const uint32_t *scancodes, int count);

/// Text that has no physical key (e.g. from an input method).
void rdpb_unicode(rdpb_session *s, int down, uint16_t codepoint);

/// The Mac clipboard now holds this text (UTF-8); offered to the remote PC. NULL or "" = nothing to offer.
void rdpb_set_clipboard(rdpb_session *s, const char *utf8);
/// Ask the remote PC to change its screen size. Ignored if the server can't resize (the picture is scaled then).
void rdpb_resize(rdpb_session *s, int width, int height, int scale_percent);
/* Call after showing a frame from the frame callback; no new frame comes until then. */
void rdpb_frame_done(rdpb_session *s);

/// Disconnects, waits for the thread to finish and frees everything. Call exactly once,
/// never from inside a callback.
void rdpb_stop(rdpb_session *s);

/// Exposed for tests: RDP scancode for a Mac key code, 0 if unknown.
uint32_t rdpb_scancode_for_mac_keycode(uint16_t mac_keycode);

#endif
