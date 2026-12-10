#include "RDPBridge.h"

#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include <freerdp/addin.h>
#include <freerdp/client.h>
#include <freerdp/client/channels.h>
#include <freerdp/client/cmdline.h>
#include <freerdp/client.h>
#include <freerdp/client/cliprdr.h>
#include <freerdp/client/disp.h>
#include <freerdp/event.h>
#include <freerdp/freerdp.h>
#include <freerdp/client/rdpgfx.h>
#include <freerdp/gdi/gdi.h>
#include <freerdp/gdi/gfx.h>
#include <freerdp/input.h>
#include <freerdp/settings.h>
#include <winpr/input.h>
#include <winpr/synch.h>

_Static_assert(RDPB_PTR_MOVE == PTR_FLAGS_MOVE, "pointer flags");
_Static_assert(RDPB_PTR_DOWN == PTR_FLAGS_DOWN, "pointer flags");
_Static_assert(RDPB_PTR_BUTTON1 == PTR_FLAGS_BUTTON1, "pointer flags");
_Static_assert(RDPB_PTR_BUTTON2 == PTR_FLAGS_BUTTON2, "pointer flags");
_Static_assert(RDPB_PTR_BUTTON3 == PTR_FLAGS_BUTTON3, "pointer flags");
_Static_assert(RDPB_PTR_WHEEL == PTR_FLAGS_WHEEL, "pointer flags");
_Static_assert(RDPB_PTR_WHEEL_NEGATIVE == PTR_FLAGS_WHEEL_NEGATIVE, "pointer flags");
_Static_assert(RDPB_PTR_HWHEEL == PTR_FLAGS_HWHEEL, "pointer flags");
_Static_assert(RDPB_SC_DELETE == RDP_SCANCODE_DELETE, "scancodes");
_Static_assert(RDPB_SC_LWIN == RDP_SCANCODE_LWIN, "scancodes");
_Static_assert(RDPB_SC_PRINTSCREEN == RDP_SCANCODE_PRINTSCREEN, "scancodes");
_Static_assert(RDPB_SC_LALT == RDP_SCANCODE_LMENU, "scancodes");
_Static_assert(RDPB_SC_LCTRL == RDP_SCANCODE_LCONTROL, "scancodes");
_Static_assert(RDPB_SC_L == RDP_SCANCODE_KEY_L, "scancodes");

struct rdpb_session {
    freerdp *instance;
    rdpb_callbacks cb;
    pthread_t thread;
    volatile int running;
    int auto_reconnect;

    /* Channel pointers are set on connect/disconnect. The ready flags are set on each channel's own
       thread; all sending to the server happens on the connection thread (run loop). */
    CliprdrClientContext *cliprdr;
    volatile int clip_ready;   /* server sent MonitorReady */
    DispClientContext *disp;
    volatile int disp_ready;   /* server sent its display-control caps */

    /* Set from the main thread (and clip_pending from MonitorReady), picked up by the run loop. */
    pthread_mutex_t lock;
    char *local_text;          /* Mac clipboard text, UTF-8 */
    volatile int clip_pending; /* announce local_text */
    volatile int want_w, want_h; /* requested size, 0 = none */
    volatile int want_scale;     /* percent, sent with the size */

    /* At most one frame on its way to the app: a busy app gets the latest picture, not a queue. */
    volatile int frame_dirty;  /* screen changed since the last frame handed over */
    volatile int frame_busy;   /* app has not called rdpb_frame_done yet */
    HANDLE wake;               /* set by rdpb_frame_done so a held-back frame goes out at once */
};

/* FreeRDP context with a pointer back to our session. */
typedef struct {
    rdpContext base;
    rdpb_session *session;
} bridge_context;

static rdpb_session *session_of(rdpContext *ctx) { return ((bridge_context *)ctx)->session; }

static void send_frame(rdpContext *ctx) {
    rdpGdi *gdi = ctx->gdi;
    rdpb_session *s = session_of(ctx);
    s->frame_dirty = 1;
    if (s->frame_busy) return; /* the run loop sends it once the app is done */
    s->frame_dirty = 0;
    if (gdi && gdi->primary_buffer && s->cb.frame) {
        s->frame_busy = 1;
        s->cb.frame(s->cb.user, gdi->primary_buffer, (int)gdi->width, (int)gdi->height, (int)gdi->stride);
    }
}

/* Start each update with an empty changed-area list, or it grows for the whole session. */
static BOOL on_begin_paint(rdpContext *ctx) {
    rdpGdi *gdi = ctx->gdi;
    if (!gdi || !gdi->primary || !gdi->primary->hdc || !gdi->primary->hdc->hwnd) return TRUE;
    HGDI_WND hwnd = gdi->primary->hdc->hwnd;
    hwnd->invalid->null = TRUE;
    hwnd->ninvalid = 0;
    return TRUE;
}

static BOOL on_end_paint(rdpContext *ctx) {
    rdpGdi *gdi = ctx->gdi;
    if (!gdi || !gdi->primary || !gdi->primary->hdc || !gdi->primary->hdc->hwnd) return TRUE;
    HGDI_RGN invalid = gdi->primary->hdc->hwnd->invalid;
    if (invalid->null) return TRUE; /* nothing changed */
    send_frame(ctx);
    return TRUE;
}

static BOOL on_desktop_resize(rdpContext *ctx) {
    rdpSettings *st = ctx->settings;
    if (!gdi_resize(ctx->gdi, freerdp_settings_get_uint32(st, FreeRDP_DesktopWidth),
                    freerdp_settings_get_uint32(st, FreeRDP_DesktopHeight)))
        return FALSE;
    send_frame(ctx);
    return TRUE;
}

/* ---- clipboard (text only) ---- */

static void clip_announce(rdpb_session *s) {
    if (!s->cliprdr || !s->clip_ready) return;
    pthread_mutex_lock(&s->lock);
    int has = s->local_text && *s->local_text;
    s->clip_pending = 0;
    pthread_mutex_unlock(&s->lock);
    CLIPRDR_FORMAT fmt = { .formatId = CF_UNICODETEXT, .formatName = NULL };
    CLIPRDR_FORMAT_LIST list = { 0 };
    list.common.msgType = CB_FORMAT_LIST;
    list.numFormats = has ? 1 : 0;
    list.formats = has ? &fmt : NULL;
    (void)s->cliprdr->ClientFormatList(s->cliprdr, &list);
}

static UINT clip_monitor_ready(CliprdrClientContext *c, const CLIPRDR_MONITOR_READY *m) {
    (void)m;
    rdpb_session *s = c->custom;
    CLIPRDR_GENERAL_CAPABILITY_SET general = { 0 };
    general.capabilitySetType = CB_CAPSTYPE_GENERAL;
    general.capabilitySetLength = CB_CAPSTYPE_GENERAL_LEN;
    general.version = CB_CAPS_VERSION_2;
    general.generalFlags = CB_USE_LONG_FORMAT_NAMES;
    CLIPRDR_CAPABILITIES caps = { 0 };
    caps.cCapabilitiesSets = 1;
    caps.capabilitySets = (CLIPRDR_CAPABILITY_SET *)&general;
    UINT rc = c->ClientCapabilities(c, &caps);
    if (rc != CHANNEL_RC_OK) return rc;
    s->clip_ready = 1;
    s->clip_pending = 1; /* the run loop sends our format list, after the caps already queued */
    return CHANNEL_RC_OK;
}

static UINT clip_server_caps(CliprdrClientContext *c, const CLIPRDR_CAPABILITIES *caps) {
    (void)c; (void)caps;
    return CHANNEL_RC_OK;
}

/* Remote copied something: accept the list and fetch the text right away. */
static UINT clip_server_format_list(CliprdrClientContext *c, const CLIPRDR_FORMAT_LIST *list) {
    CLIPRDR_FORMAT_LIST_RESPONSE resp = { 0 };
    resp.common.msgType = CB_FORMAT_LIST_RESPONSE;
    resp.common.msgFlags = CB_RESPONSE_OK;
    UINT rc = c->ClientFormatListResponse(c, &resp);
    if (rc != CHANNEL_RC_OK) return rc;
    for (UINT32 i = 0; i < list->numFormats; i++) {
        if (list->formats[i].formatId == CF_UNICODETEXT) {
            CLIPRDR_FORMAT_DATA_REQUEST req = { 0 };
            req.common.msgType = CB_FORMAT_DATA_REQUEST;
            req.requestedFormatId = CF_UNICODETEXT;
            return c->ClientFormatDataRequest(c, &req);
        }
    }
    return CHANNEL_RC_OK;
}

static UINT clip_server_format_list_response(CliprdrClientContext *c, const CLIPRDR_FORMAT_LIST_RESPONSE *r) {
    (void)c; (void)r;
    return CHANNEL_RC_OK;
}

static UINT clip_server_data_response(CliprdrClientContext *c, const CLIPRDR_FORMAT_DATA_RESPONSE *r) {
    rdpb_session *s = c->custom;
    if ((r->common.msgFlags & CB_RESPONSE_FAIL) || !r->requestedFormatData || !s->cb.clipboard) return CHANNEL_RC_OK;
    size_t chars = r->common.dataLen / sizeof(WCHAR);
    char *utf8 = ConvertWCharNToUtf8Alloc((const WCHAR *)r->requestedFormatData, chars, NULL);
    if (utf8) {
        s->cb.clipboard(s->cb.user, utf8);
        free(utf8);
    }
    return CHANNEL_RC_OK;
}

/* Remote pastes: send the Mac text as UTF-16 with its terminator. */
static UINT clip_server_data_request(CliprdrClientContext *c, const CLIPRDR_FORMAT_DATA_REQUEST *req) {
    rdpb_session *s = c->custom;
    WCHAR *wide = NULL;
    size_t len = 0;
    if (req->requestedFormatId == CF_UNICODETEXT) {
        pthread_mutex_lock(&s->lock);
        if (s->local_text) wide = ConvertUtf8ToWCharAlloc(s->local_text, &len);
        pthread_mutex_unlock(&s->lock);
    }
    CLIPRDR_FORMAT_DATA_RESPONSE resp = { 0 };
    resp.common.msgType = CB_FORMAT_DATA_RESPONSE;
    resp.common.msgFlags = wide ? CB_RESPONSE_OK : CB_RESPONSE_FAIL;
    resp.common.dataLen = wide ? (UINT32)((len + 1) * sizeof(WCHAR)) : 0;
    resp.requestedFormatData = (const BYTE *)wide;
    UINT rc = c->ClientFormatDataResponse(c, &resp);
    free(wide);
    return rc;
}

static UINT clip_ignore_lock(CliprdrClientContext *c, const CLIPRDR_LOCK_CLIPBOARD_DATA *l) { (void)c; (void)l; return CHANNEL_RC_OK; }
static UINT clip_ignore_unlock(CliprdrClientContext *c, const CLIPRDR_UNLOCK_CLIPBOARD_DATA *l) { (void)c; (void)l; return CHANNEL_RC_OK; }

/* ---- display resize ---- */

static UINT disp_caps(DispClientContext *d, UINT32 max_monitors, UINT32 a, UINT32 b) {
    (void)max_monitors; (void)a; (void)b;
    ((rdpb_session *)d->custom)->disp_ready = 1;
    return CHANNEL_RC_OK;
}

/* Windows only accepts 100, 140 or 180 here. */
static UINT32 device_scale(int scale) { return scale < 120 ? 100 : scale < 160 ? 140 : 180; }

static int clamp_scale(int scale) { return scale < 100 ? 100 : scale > 500 ? 500 : scale; }

static void disp_send_pending(rdpb_session *s, rdpSettings *st) {
    if (!s->disp || !s->disp_ready) return;
    pthread_mutex_lock(&s->lock);
    int w = s->want_w, h = s->want_h, scale = s->want_scale;
    s->want_w = s->want_h = 0;
    pthread_mutex_unlock(&s->lock);
    if (w <= 0 || h <= 0) return;
    if ((UINT32)w == freerdp_settings_get_uint32(st, FreeRDP_DesktopWidth) &&
        (UINT32)h == freerdp_settings_get_uint32(st, FreeRDP_DesktopHeight) &&
        (UINT32)scale == freerdp_settings_get_uint32(st, FreeRDP_DesktopScaleFactor)) return;
    DISPLAY_CONTROL_MONITOR_LAYOUT layout = { 0 };
    layout.Flags = DISPLAY_CONTROL_MONITOR_PRIMARY;
    layout.Width = (UINT32)w;
    layout.Height = (UINT32)h;
    layout.Orientation = ORIENTATION_LANDSCAPE;
    layout.DesktopScaleFactor = (UINT32)scale;
    layout.DeviceScaleFactor = device_scale(scale);
    (void)freerdp_settings_set_uint32(st, FreeRDP_DesktopScaleFactor, (UINT32)scale);
    (void)s->disp->SendMonitorLayout(s->disp, 1, &layout);
}

/* ---- channel hookup (connection thread) ---- */

static void on_channel_connected(void *context, const ChannelConnectedEventArgs *e) {
    rdpb_session *s = session_of(context);
    if (strcmp(e->name, CLIPRDR_SVC_CHANNEL_NAME) == 0) {
        CliprdrClientContext *c = e->pInterface;
        c->custom = s;
        c->MonitorReady = clip_monitor_ready;
        c->ServerCapabilities = clip_server_caps;
        c->ServerFormatList = clip_server_format_list;
        c->ServerFormatListResponse = clip_server_format_list_response;
        c->ServerLockClipboardData = clip_ignore_lock;
        c->ServerUnlockClipboardData = clip_ignore_unlock;
        c->ServerFormatDataRequest = clip_server_data_request;
        c->ServerFormatDataResponse = clip_server_data_response;
        s->cliprdr = c;
    } else if (strcmp(e->name, DISP_DVC_CHANNEL_NAME) == 0) {
        DispClientContext *d = e->pInterface;
        d->custom = s;
        d->DisplayControlCaps = disp_caps;
        s->disp = d;
    } else if (strcmp(e->name, RDPGFX_DVC_CHANNEL_NAME) == 0) {
        /* Not freerdp_client_OnChannelConnectedEventHandler: it assumes an rdpClientContext and would
           write over bridge_context. */
        gdi_graphics_pipeline_init(((rdpContext *)context)->gdi, (RdpgfxClientContext *)e->pInterface);
    }
}

static void on_channel_disconnected(void *context, const ChannelDisconnectedEventArgs *e) {
    rdpb_session *s = session_of(context);
    if (strcmp(e->name, CLIPRDR_SVC_CHANNEL_NAME) == 0) { s->cliprdr = NULL; s->clip_ready = 0; }
    else if (strcmp(e->name, DISP_DVC_CHANNEL_NAME) == 0) { s->disp = NULL; s->disp_ready = 0; }
    else if (strcmp(e->name, RDPGFX_DVC_CHANNEL_NAME) == 0)
        gdi_graphics_pipeline_uninit(((rdpContext *)context)->gdi, (RdpgfxClientContext *)e->pInterface);
}

static BOOL on_pre_connect(freerdp *instance) {
    PubSub_SubscribeChannelConnected(instance->context->pubSub, on_channel_connected);
    PubSub_SubscribeChannelDisconnected(instance->context->pubSub, on_channel_disconnected);
    return TRUE;
}

static BOOL on_post_connect(freerdp *instance) {
    if (!gdi_init(instance, PIXEL_FORMAT_BGRA32)) return FALSE;
    instance->context->update->BeginPaint = on_begin_paint;
    instance->context->update->EndPaint = on_end_paint;
    instance->context->update->DesktopResize = on_desktop_resize;
    return TRUE;
}

static void on_post_disconnect(freerdp *instance) {
    PubSub_UnsubscribeChannelConnected(instance->context->pubSub, on_channel_connected);
    PubSub_UnsubscribeChannelDisconnected(instance->context->pubSub, on_channel_disconnected);
    gdi_free(instance);
}

static DWORD on_verify_cert(freerdp *instance, const char *host, UINT16 port, const char *common_name,
                            const char *subject, const char *issuer, const char *fingerprint, DWORD flags) {
    (void)issuer; (void)flags;
    rdpb_session *s = session_of(instance->context);
    if (!s->cb.verify_cert) return 0;
    return (DWORD)s->cb.verify_cert(s->cb.user, host, port, common_name, subject, fingerprint, 0);
}

static DWORD on_verify_changed_cert(freerdp *instance, const char *host, UINT16 port, const char *common_name,
                                    const char *subject, const char *issuer, const char *new_fingerprint,
                                    const char *old_subject, const char *old_issuer, const char *old_fingerprint,
                                    DWORD flags) {
    (void)issuer; (void)old_subject; (void)old_issuer; (void)old_fingerprint; (void)flags;
    rdpb_session *s = session_of(instance->context);
    if (!s->cb.verify_cert) return 0;
    return (DWORD)s->cb.verify_cert(s->cb.user, host, port, common_name, subject, new_fingerprint, 1);
}

/* FreeRDP asks before each reconnect attempt; returns ms to wait after a failed one, -1 = give up. */
static SSIZE_T on_retry(freerdp *instance, const char *what, size_t current, void *userarg) {
    (void)what; (void)userarg;
    rdpb_session *s = session_of(instance->context);
    if (!s->running) return -1;
    if (s->cb.reconnecting) s->cb.reconnecting(s->cb.user, (int)current + 1);
    return 2000;
}

static void *run(void *arg) {
    rdpb_session *s = arg;
    freerdp *instance = s->instance;
    rdpContext *ctx = instance->context;
    uint32_t error = 0;
    const char *message = NULL;

    if (!freerdp_connect(instance)) {
        error = freerdp_get_last_error(ctx);
        if (error == 0) error = 1;
        message = freerdp_get_last_error_string(error);
    } else {
        HANDLE handles[MAXIMUM_WAIT_OBJECTS];
        while (s->running && !freerdp_shall_disconnect_context(ctx)) {
            DWORD n = freerdp_get_event_handles(ctx, handles, ARRAYSIZE(handles) - 1);
            if (n == 0) { error = 2; message = "Could not read connection events."; break; }
            handles[n++] = s->wake;
            if (WaitForMultipleObjects(n, handles, FALSE, 100) == WAIT_FAILED) { error = 3; message = "Waiting on the connection failed."; break; }
            if (!freerdp_check_event_handles(ctx)) {
                /* Network drop: FreeRDP logs back into the same Windows session (no password prompt). */
                if (s->running && s->auto_reconnect && client_auto_reconnect_ex(instance, NULL)) {
                    instance->CurrentReconnectCount = 0;
                    if (s->cb.reconnecting) s->cb.reconnecting(s->cb.user, 0);
                    s->frame_dirty = 1;
                    continue;
                }
                if (!freerdp_shall_disconnect_context(ctx)) {
                    error = freerdp_get_last_error(ctx);
                    message = error ? freerdp_get_last_error_string(error) : NULL;
                }
                break;
            }
            if (s->clip_pending) clip_announce(s);
            if (s->want_w) disp_send_pending(s, ctx->settings);
            ResetEvent(s->wake);
            if (s->frame_dirty && !s->frame_busy) send_frame(ctx);
        }
        freerdp_disconnect(instance);
    }
    if (s->cb.ended) s->cb.ended(s->cb.user, s->running ? error : 0, s->running ? message : NULL);
    return NULL;
}

/* Use the channel plugins compiled into libfreerdp-client (clipboard, display control). */
static void register_addins(void) { (void)freerdp_register_addin_provider(freerdp_channels_load_static_addin_entry, 0); }

rdpb_session *rdpb_start(const char *host, int port, const char *username, const char *domain,
                         const char *password, int width, int height, int scale_percent,
                         const rdpb_options *options, rdpb_callbacks callbacks) {
    static const rdpb_options defaults = { .color_depth = 32, .clipboard = 1, .font_smoothing = 1, .themes = 1, .composition = 1, .auto_reconnect = 1 };
    const rdpb_options *o = options ? options : &defaults;
    int depth = (o->color_depth == 16 || o->color_depth == 24) ? o->color_depth : 32;
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, register_addins);
    rdpb_session *s = calloc(1, sizeof(*s));
    if (!s) return NULL;
    s->cb = callbacks;
    s->auto_reconnect = o->auto_reconnect != 0;
    pthread_mutex_init(&s->lock, NULL);

    freerdp *instance = freerdp_new();
    if (!instance) { pthread_mutex_destroy(&s->lock); free(s); return NULL; }
    instance->ContextSize = sizeof(bridge_context);
    instance->PreConnect = on_pre_connect;
    instance->PostConnect = on_post_connect;
    instance->PostDisconnect = on_post_disconnect;
    instance->RetryDialog = on_retry;
    instance->VerifyCertificateEx = on_verify_cert;
    instance->VerifyChangedCertificateEx = on_verify_changed_cert;
    instance->LoadChannels = freerdp_client_load_channels;
    if (!freerdp_context_new(instance)) { freerdp_free(instance); pthread_mutex_destroy(&s->lock); free(s); return NULL; }
    ((bridge_context *)instance->context)->session = s;
    s->instance = instance;

    rdpSettings *st = instance->context->settings;
    BOOL ok = freerdp_settings_set_string(st, FreeRDP_ServerHostname, host) &&
              freerdp_settings_set_uint32(st, FreeRDP_ServerPort, (UINT32)port) &&
              freerdp_settings_set_uint32(st, FreeRDP_DesktopWidth, (UINT32)width) &&
              freerdp_settings_set_uint32(st, FreeRDP_DesktopHeight, (UINT32)height) &&
              freerdp_settings_set_uint32(st, FreeRDP_DesktopScaleFactor, (UINT32)clamp_scale(scale_percent)) &&
              freerdp_settings_set_uint32(st, FreeRDP_DeviceScaleFactor, device_scale(clamp_scale(scale_percent))) &&
              /* Sound: Mac speakers (rdpsnd "mac" backend), left on the remote PC, or none. */
              freerdp_settings_set_bool(st, FreeRDP_AudioPlayback, o->sound == 0) &&
              freerdp_settings_set_bool(st, FreeRDP_RemoteConsoleAudio, o->sound == 1) &&
              freerdp_settings_set_uint32(st, FreeRDP_ColorDepth, (UINT32)depth) &&
              freerdp_settings_set_bool(st, FreeRDP_DisableWallpaper, !o->wallpaper) &&
              freerdp_settings_set_bool(st, FreeRDP_AllowFontSmoothing, o->font_smoothing != 0) &&
              freerdp_settings_set_bool(st, FreeRDP_DisableMenuAnims, !o->animations) &&
              freerdp_settings_set_bool(st, FreeRDP_DisableThemes, !o->themes) &&
              freerdp_settings_set_bool(st, FreeRDP_DisableFullWindowDrag, !o->window_drag) &&
              freerdp_settings_set_bool(st, FreeRDP_AllowDesktopComposition, o->composition != 0) &&
              freerdp_settings_set_bool(st, FreeRDP_ConsoleSession, o->admin_session != 0) &&
              freerdp_settings_set_bool(st, FreeRDP_SoftwareGdi, TRUE) &&
              freerdp_settings_set_bool(st, FreeRDP_RemoteFxCodec, TRUE) &&
              freerdp_settings_set_bool(st, FreeRDP_NSCodec, TRUE) &&
              freerdp_settings_set_bool(st, FreeRDP_FastPathOutput, TRUE) &&
              freerdp_settings_set_bool(st, FreeRDP_RedirectClipboard, o->clipboard != 0) &&
              freerdp_settings_set_bool(st, FreeRDP_SupportDisplayControl, TRUE) &&
              freerdp_settings_set_bool(st, FreeRDP_DynamicResolutionUpdate, TRUE) &&
              freerdp_settings_set_bool(st, FreeRDP_AutoReconnectionEnabled, o->auto_reconnect != 0) &&
              freerdp_settings_set_uint32(st, FreeRDP_AutoReconnectMaxRetries, 5) &&
              /* Speed: the modern graphics pipeline sends compressed changes with flow control instead of raw
                 bitmaps, and auto-detect lets the server drop wallpaper/animations on slow links. */
              freerdp_settings_set_bool(st, FreeRDP_SupportGraphicsPipeline, TRUE) &&
              freerdp_settings_set_uint32(st, FreeRDP_ConnectionType, CONNECTION_TYPE_AUTODETECT) &&
              freerdp_settings_set_bool(st, FreeRDP_NetworkAutoDetect, TRUE);
    if (ok) freerdp_performance_flags_make(st); /* turn the effect switches above into the flags sent */
    if (ok && o->share_path && *o->share_path) {
        /* The Mac folder appears in Windows Explorer as a drive ("Mac on <this Mac>"). */
        const char *drive[] = { "drive", (o->share_name && *o->share_name) ? o->share_name : "Mac", o->share_path };
        ok = freerdp_settings_set_bool(st, FreeRDP_DeviceRedirection, TRUE) &&
             freerdp_client_add_device_channel(st, 3, drive);
    }
    if (ok && username && *username) ok = freerdp_settings_set_string(st, FreeRDP_Username, username);
    if (ok && domain && *domain) ok = freerdp_settings_set_string(st, FreeRDP_Domain, domain);
    if (ok && password && *password) ok = freerdp_settings_set_string(st, FreeRDP_Password, password);
    if (ok) ok = (s->wake = CreateEvent(NULL, TRUE, FALSE, NULL)) != NULL;
    if (!ok) { rdpb_stop(s); return NULL; }

    s->running = 1;
    if (pthread_create(&s->thread, NULL, run, s) != 0) { s->running = 0; rdpb_stop(s); return NULL; }
    return s;
}

void rdpb_mouse(rdpb_session *s, uint16_t flags, uint16_t x, uint16_t y) {
    if (s && s->running && s->instance->context->input) freerdp_input_send_mouse_event(s->instance->context->input, flags, x, y);
}

uint32_t rdpb_scancode_for_mac_keycode(uint16_t mac_keycode) {
    DWORD vk = GetVirtualKeyCodeFromKeycode((DWORD)mac_keycode, WINPR_KEYCODE_TYPE_APPLE);
    if (vk == VK_NONE) return 0;
    return GetVirtualScanCodeFromVirtualKeyCode(vk, WINPR_KBD_TYPE_IBM_ENHANCED);
}

void rdpb_key(rdpb_session *s, int down, uint16_t mac_keycode) {
    if (!s || !s->running || !s->instance->context->input) return;
    uint32_t sc = rdpb_scancode_for_mac_keycode(mac_keycode);
    if (sc) freerdp_input_send_keyboard_event_ex(s->instance->context->input, down ? TRUE : FALSE, FALSE, sc);
}

void rdpb_send_keys(rdpb_session *s, const uint32_t *scancodes, int count) {
    if (!s || !s->running || !s->instance->context->input || !scancodes) return;
    rdpInput *in = s->instance->context->input;
    for (int i = 0; i < count; i++) freerdp_input_send_keyboard_event_ex(in, TRUE, FALSE, scancodes[i]);
    for (int i = count - 1; i >= 0; i--) freerdp_input_send_keyboard_event_ex(in, FALSE, FALSE, scancodes[i]);
}

void rdpb_unicode(rdpb_session *s, int down, uint16_t codepoint) {
    if (s && s->running && s->instance->context->input)
        freerdp_input_send_unicode_keyboard_event(s->instance->context->input, down ? 0 : KBD_FLAGS_RELEASE, codepoint);
}

void rdpb_set_clipboard(rdpb_session *s, const char *utf8) {
    if (!s) return;
    char *copy = (utf8 && *utf8) ? strdup(utf8) : NULL;
    pthread_mutex_lock(&s->lock);
    free(s->local_text);
    s->local_text = copy;
    s->clip_pending = 1;
    pthread_mutex_unlock(&s->lock);
}

void rdpb_frame_done(rdpb_session *s) {
    if (!s) return;
    s->frame_busy = 0;
    if (s->frame_dirty) SetEvent(s->wake);
}

void rdpb_resize(rdpb_session *s, int width, int height, int scale_percent) {
    if (!s) return;
    width &= ~1; /* Windows wants an even width */
    if (width < DISPLAY_CONTROL_MIN_MONITOR_WIDTH) width = DISPLAY_CONTROL_MIN_MONITOR_WIDTH;
    if (width > DISPLAY_CONTROL_MAX_MONITOR_WIDTH) width = DISPLAY_CONTROL_MAX_MONITOR_WIDTH;
    if (height < DISPLAY_CONTROL_MIN_MONITOR_HEIGHT) height = DISPLAY_CONTROL_MIN_MONITOR_HEIGHT;
    if (height > DISPLAY_CONTROL_MAX_MONITOR_HEIGHT) height = DISPLAY_CONTROL_MAX_MONITOR_HEIGHT;
    pthread_mutex_lock(&s->lock);
    s->want_w = width;
    s->want_h = height;
    s->want_scale = clamp_scale(scale_percent);
    pthread_mutex_unlock(&s->lock);
}

void rdpb_stop(rdpb_session *s) {
    if (!s) return;
    if (s->running) {
        s->running = 0;
        freerdp_abort_connect_context(s->instance->context);
        pthread_join(s->thread, NULL);
    }
    if (s->instance) {
        freerdp_context_free(s->instance);
        freerdp_free(s->instance);
    }
    if (s->wake) CloseHandle(s->wake);
    free(s->local_text);
    pthread_mutex_destroy(&s->lock);
    free(s);
}
