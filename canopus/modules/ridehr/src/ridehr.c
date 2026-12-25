/* RideHR for p67cn 3.101.048. Commands are one ASCII byte per write.
 * 1 cycling, 4 sport list, 2 HR on, 0 HR off and cancel pending navigation.
 * Native Compass redirection is an explicit, session-only Manager option. */
#ifndef CANOPUS_HOST
#include "canopus_module_entry.h"
#ifndef CANOPUS_VENEER_XIAOMI_BAND_10_PRO_3_101_048_H
#error "RideHR requires the regenerated p67 3.101.048 target"
#endif
#else
#include "canopus_services.h"
#endif
#include "canopus_ui.h"
#include "canopus_strings.h"
#define RIDEHR_VERSION "1.3.0"

#define TR(ctx, key) text_or_key(canopus_i18n_tr(ctx, STR_##key), #key)

static const char *text_or_key(const char *text, const char *key)
{
    return text && text[0] ? text : key;
}

static uint32_t text_len(const char *text)
{
    uint32_t n = 0u;
    while (text[n] != '\0') n++;
    return n;
}

#ifndef CANOPUS_HOST
/* Exact 3.101.048 dependencies, never shared with the HyperOS 4 port. */
#define ADDR_HR_BC_CTX         ((uintptr_t)0x20112DFCu)
#define ADDR_PAGE_ROUTER       ((uintptr_t)0x200EB6E0u)
#define ADDR_SPORT_END_CB      (0x0C56512Cu | 1u)
#define ADDR_KEEP_CONN_STATE   (0x0C565E4Cu | 1u)

#endif

#define SPORT_RIDE_OUTDOOR     6u
#define EVT_SPORT_END_ID       0x0016001Bu
#define IPC_HRS_CTRL_ID        0x00170015u

typedef void (*router_fn)(const void *req);

/* Verified 48-byte NuttX file_operations layout on p67 */
struct p67_file_operations {
    int     (*open)(void *filep);
    int     (*close)(void *filep);
    int32_t (*read)(void *filep, char *buf, size_t buflen);
    int32_t (*write)(void *filep, const char *buf, size_t buflen);
    int64_t (*seek)(void *filep, int64_t offset, int whence);
    int     (*ioctl)(void *filep, int cmd, unsigned long arg);
    void   *reserved[6];
};

struct wf_sport_payload {
    uint32_t sport_type;
    uint32_t extra;
};

struct wf_sport_evt {
    uint32_t pad0;
    uint32_t pad1;
    const struct wf_sport_payload *data;
};

struct p67_page_req {
    uint32_t reserved0;      /* +0x00 */
    uint16_t page_id;        /* +0x04 */
    uint16_t app_id;         /* +0x06 */
    uint8_t  launch_mode;    /* +0x08 (0 = STANDARD PUSH) */
    uint8_t  pad[3];         /* +0x09..+0x0B */
    void    *param;          /* +0x0C */
    const char *pkg;         /* +0x10 (used by router[5] go_home) */
    uint32_t reserved1[6];   /* +0x14..+0x2B */
};

enum { EV_LAUNCH_RIDE = 1, EV_LAUNCH_LIST, EV_TOGGLE_HR, EV_REFRESH, EV_COMPASS };

static const struct canopus_context_v1 *s_ctx;
static uint8_t s_drv_registered, s_ui_registered, s_router_hooked;
static router_fn s_orig_start_page, s_orig_start_app;
static uint8_t s_push_cycling, s_started_hr, s_failed;
/* Only one one-shot timer is armed at a time on the serialized UI task. */
static int32_t s_pending = -1;
static uint8_t s_busy;
enum { HOME, SPORT, CYCLING, WATCHFACE, TIMER_COUNT };
static const uint32_t delays[TIMER_COUNT] = { 120, 300, 320, 150 };
static int32_t timers[TIMER_COUNT] = { -1, -1, -1, -1 };

static void zero_bytes(uint8_t *dst, uint32_t len)
{
    for (uint32_t i = 0u; i < len; i++) dst[i] = 0u;
}

static uint32_t is_hr_broadcast_on(void)
{
    volatile uint8_t *flags = (volatile uint8_t *)(ADDR_HR_BC_CTX + 0x14u);
    return ((*flags & 0x01u) != 0u) ? 1u : 0u;
}

static int32_t start_hr_broadcast(void)
{
    volatile uint8_t *flags = (volatile uint8_t *)(ADDR_HR_BC_CTX + 0x14u);
    volatile uint32_t *sub = (volatile uint32_t *)(ADDR_HR_BC_CTX + 0x08u);
    volatile uint32_t *cb = (volatile uint32_t *)(ADDR_HR_BC_CTX + 0x10u);
    if (is_hr_broadcast_on()) return 0;

    /* Zero denotes an empty stock slot. Reuse any valid stock registration
     * on retry. Both callbacks are firmware-owned, never pointers into us. */
    if (!*sub) {
        *sub = canopus_fw_evt_sub(EVT_SPORT_END_ID, (uintptr_t)ADDR_SPORT_END_CB, 0u, 0u);
        if (!*sub) return CANOPUS_SVC_ERR_IO;
    }
    if (!*cb) {
        *cb = canopus_fw_hrs_cb_reg(0x15u, (uintptr_t)ADDR_KEEP_CONN_STATE);
        if (!*cb) return CANOPUS_SVC_ERR_IO;
    }
    /* Naturally aligned IPC payload. The stock send function has no ACK. */
    uint32_t msg[0xA4 / sizeof(uint32_t)] = { IPC_HRS_CTRL_ID, 1u };
    *flags |= 1u;
    canopus_fw_hrs_ipc_send(msg, 0u, 0u);
    return 0;
}

static void stop_hr_broadcast(void)
{
    canopus_fw_stop_hr_bc();
}

static int32_t go_home_cleanly(void)
{
    static const char s_home_pkg[] = "com.xiaomi.miwear.home";
    struct p67_page_req req;
    zero_bytes((uint8_t *)&req, sizeof(req));
    req.pkg = s_home_pkg;

    volatile uintptr_t *router = (volatile uintptr_t *)ADDR_PAGE_ROUTER;
    router_fn go_home = (router_fn)(uintptr_t)router[5];
    if (!go_home) return CANOPUS_SVC_ERR_STATE;
    go_home(&req);
    return 0;
}

static void open_sport_app_root(void)
{
    struct wf_sport_payload payload;
    struct wf_sport_evt evt;
    payload.sport_type = 0u; /* 0 => router[2] start_app(app_id=0x0F) */
    payload.extra = 0u;
    evt.pad0 = 0u;
    evt.pad1 = 0u;
    evt.data = &payload;

    canopus_fw_wf_launch_sport(&evt);
}

static int32_t push_outdoor_cycling_page(void)
{
    uint32_t sport_param[10];
    struct p67_page_req req;
    zero_bytes((uint8_t *)sport_param, sizeof(sport_param));
    zero_bytes((uint8_t *)&req, sizeof(req));

    sport_param[0] = SPORT_RIDE_OUTDOOR;
    req.page_id = 6u;
    req.app_id = 0x0Fu;
    req.launch_mode = 0u; /* STANDARD PUSH */
    req.param = (void *)sport_param;

    volatile uintptr_t *router = (volatile uintptr_t *)ADDR_PAGE_ROUTER;
    router_fn start_page = (router_fn)(uintptr_t)router[1];
    if (!start_page) return CANOPUS_SVC_ERR_STATE;
    start_page(&req);
    return 0;
}

static int32_t finish_sequence(int32_t rc)
{
    if (rc && s_started_hr && is_hr_broadcast_on()) stop_hr_broadcast();
    s_failed = rc != 0;
    s_started_hr = 0;
    s_pending = -1;
    s_busy = 0;
    return rc;
}

static int32_t schedule(int32_t id)
{
    s_pending = id;
    int32_t rc = s_ctx->time->timer_start(s_ctx, id);
    return rc ? finish_sequence(rc) : 0;
}

static void advance(const struct canopus_context_v1 *ctx, int32_t id, void *data)
{
    (void)data;
    if (!s_busy || !s_ctx || ctx != s_ctx || id < 0 || id != s_pending) return;
    s_pending = -1;
    if (id == timers[HOME]) {
        if (go_home_cleanly()) finish_sequence(CANOPUS_SVC_ERR_STATE);
        else schedule(timers[SPORT]);
    } else if (id == timers[CYCLING]) {
        finish_sequence(push_outdoor_cycling_page());
    } else {
        if (!((volatile uintptr_t *)ADDR_PAGE_ROUTER)[2]) {
            finish_sequence(CANOPUS_SVC_ERR_STATE);
            return;
        }
        open_sport_app_root();
        if (s_push_cycling) schedule(timers[CYCLING]);
        else finish_sequence(0);
    }
}

static int32_t launch(uint8_t from_manager, uint8_t cycling)
{
    if (!s_ctx) return CANOPUS_SVC_ERR_STATE;
    if (s_busy) return CANOPUS_SVC_ERR_BUSY;
    volatile uintptr_t *router = (volatile uintptr_t *)ADDR_PAGE_ROUTER;
    if (!router[2] || (from_manager && !router[5]) || (cycling && !router[1]))
        return CANOPUS_SVC_ERR_STATE;
    s_busy = 1;
    s_push_cycling = cycling;
    s_failed = 0;
    uint8_t was_on = is_hr_broadcast_on();
    int32_t rc = start_hr_broadcast();
    if (rc) return finish_sequence(rc);
    s_started_hr = !was_on;
    return schedule(from_manager ? timers[HOME] : timers[WATCHFACE]);
}

static int32_t set_hr(uint8_t enabled)
{
    if (!s_ctx) return CANOPUS_SVC_ERR_STATE;
    if (s_busy) {
        if (enabled || s_pending < 0) return CANOPUS_SVC_ERR_BUSY;
        int32_t rc = s_ctx->time->timer_stop(s_ctx, s_pending);
        if (rc) return rc;
        finish_sequence(0);
    }
    int32_t rc = 0;
    if (enabled) rc = start_hr_broadcast();
    else if (is_hr_broadcast_on()) stop_hr_broadcast();
    s_failed = rc != 0;
    return rc;
}

/* The request has no proven watchface-origin tag. By default leave both
 * slots untouched. In legacy mode forward all unhandled requests. */
static void route(const void *raw, router_fn original)
{
    const struct p67_page_req *req = raw;
    if (s_router_hooked && req && req->app_id == 0x18u && launch(0, 1) == 0) return;
    if (original) original(raw);
}

static void ridehr_start_page_hook(const void *req) { route(req, s_orig_start_page); }
static void ridehr_start_app_hook(const void *req) { route(req, s_orig_start_app); }

static int32_t set_compass(uint8_t enabled)
{
    if (enabled == s_router_hooked) return 0;
    volatile uintptr_t *router = (volatile uintptr_t *)ADDR_PAGE_ROUTER;
    const uintptr_t page = (uintptr_t)ridehr_start_page_hook;
    const uintptr_t app = (uintptr_t)ridehr_start_app_hook;
    if (enabled) {
        if (!router[1] || !router[2] || router[1] == page || router[2] == app)
            return CANOPUS_SVC_ERR_STATE;
        s_orig_start_page = (router_fn)router[1];
        s_orig_start_app = (router_fn)router[2];
        router[1] = page;
        router[2] = app;
        s_router_hooked = 1;
    } else {
        s_router_hooked = 0;
        if (router[1] == page) router[1] = (uintptr_t)s_orig_start_page;
        if (router[2] == app) router[2] = (uintptr_t)s_orig_start_app;
    }
    return 0;
}

/* ---- /dev/ridehr char driver for Watchface one-tap trigger ---- */
static int ridehr_open(void *filep) { (void)filep; return s_ctx ? 0 : CANOPUS_SVC_ERR_STATE; }
static int ridehr_close(void *filep) { (void)filep; return 0; }

static int32_t ridehr_write(void *filep, const char *buf, size_t buflen)
{
    (void)filep;
    if (!buflen) return 0;
    if (!buf || buflen != 1) return CANOPUS_SVC_ERR_ARGUMENT;
    int32_t rc;
    switch (*buf) {
    case '1': rc = launch(0, 1); break;
    case '4': rc = launch(0, 0); break;
    case '2': rc = set_hr(1); break;
    case '0': rc = set_hr(0); break;
    default: return CANOPUS_SVC_ERR_ARGUMENT;
    }
    return rc ? rc : 1;
}

static const struct p67_file_operations g_ridehr_fops = {
    .open  = ridehr_open,
    .close = ridehr_close,
    .read  = (void *)0,
    .write = ridehr_write,
    .seek  = (void *)0,
    .ioctl = (void *)0,
    .reserved = { 0, 0, 0, 0, 0, 0 },
};

/* ---- Canopus Manager UI ---- */
static int32_t render(const struct canopus_context_v1 *ctx, struct canopus_ui_context_v1 *ui)
{
    struct canopus_ui_tree_v1 *tree = 0;
    uint32_t hr_on = is_hr_broadcast_on();
    const char *title = TR(ctx, TITLE);
    const char *status_lbl = TR(ctx, STATUS_LABEL);
    const char *status_val = s_failed ? TR(ctx, FAILED) :
        (s_busy ? TR(ctx, STARTING) : (hr_on ? TR(ctx, STATUS_ON) : TR(ctx, STATUS_OFF)));
    const char *compass_lbl = TR(ctx, COMPASS);
    const char *compass_hint = TR(ctx, COMPASS_HINT);
    const char *launch_lbl = TR(ctx, LAUNCH_RIDE);
    const char *launch_hint = TR(ctx, LAUNCH_HINT);
    const char *list_lbl = TR(ctx, LAUNCH_LIST);
    const char *list_hint = TR(ctx, LAUNCH_LIST_HINT);
    const char *sw_lbl = TR(ctx, HR_SWITCH);
    const char *sw_hint = TR(ctx, HR_SWITCH_HINT);
    const char *ref_lbl = TR(ctx, REFRESH);

    struct canopus_ui_navigation_page_props_v1 page = {
        sizeof(page), title, text_len(title)
    };
    struct canopus_ui_status_row_props_v1 status = {
        sizeof(status), status_lbl, text_len(status_lbl), status_val, text_len(status_val)
    };
    struct canopus_ui_action_row_props_v1 launch = {
        sizeof(launch), launch_lbl, text_len(launch_lbl),
        launch_hint, text_len(launch_hint), EV_LAUNCH_RIDE, !s_busy
    };
    struct canopus_ui_action_row_props_v1 list_act = {
        sizeof(list_act), list_lbl, text_len(list_lbl),
        list_hint, text_len(list_hint), EV_LAUNCH_LIST, !s_busy
    };
    struct canopus_ui_switch_row_props_v1 toggle = {
        sizeof(toggle), sw_lbl, text_len(sw_lbl),
        sw_hint, text_len(sw_hint), EV_TOGGLE_HR, hr_on, 1u
    };
    struct canopus_ui_switch_row_props_v1 compass = {
        sizeof(compass), compass_lbl, text_len(compass_lbl),
        compass_hint, text_len(compass_hint), EV_COMPASS, s_router_hooked, 1u
    };
    struct canopus_ui_action_row_props_v1 refresh = {
        sizeof(refresh), ref_lbl, text_len(ref_lbl), "", 0u, EV_REFRESH, 1u
    };

    int32_t rc = ctx->ui->tree_begin(ui, &tree);
    if (rc != CANOPUS_UI_OK) return rc;
    rc = ctx->ui->navigation_page(tree, 1u, &page);
    if (rc == CANOPUS_UI_OK) rc = ctx->ui->status_row(tree, 2u, &status);
    if (rc == CANOPUS_UI_OK) rc = ctx->ui->action_row(tree, 3u, &launch);
    if (rc == CANOPUS_UI_OK) rc = ctx->ui->action_row(tree, 4u, &list_act);
    if (rc == CANOPUS_UI_OK) rc = ctx->ui->switch_row(tree, 5u, &toggle);
    if (rc == CANOPUS_UI_OK) rc = ctx->ui->action_row(tree, 6u, &refresh);
    if (rc == CANOPUS_UI_OK) rc = ctx->ui->switch_row(tree, 7u, &compass);
    if (rc == CANOPUS_UI_OK) rc = ctx->ui->end(tree);
    if (rc == CANOPUS_UI_OK) return ctx->ui->tree_commit(tree);
    ctx->ui->tree_abort(tree);
    return rc;
}

static int32_t on_open(const struct canopus_context_v1 *ctx, struct canopus_ui_context_v1 *ui,
                       void *user_data)
{
    (void)user_data;
    return render(ctx, ui);
}

static int32_t on_event(const struct canopus_context_v1 *ctx, struct canopus_ui_context_v1 *ui,
                        const struct canopus_ui_event_v1 *event, void *user_data)
{
    (void)user_data;
    if (event->type != CANOPUS_UI_EVENT_ACTIVATE &&
        event->type != CANOPUS_UI_EVENT_VALUE_CHANGED) {
        return CANOPUS_UI_OK;
    }
    int32_t rc = 0;
    switch (event->event_id) {
    case EV_LAUNCH_RIDE: rc = launch(1, 1); break;
    case EV_LAUNCH_LIST: rc = launch(1, 0); break;
    case EV_TOGGLE_HR: rc = set_hr(!is_hr_broadcast_on()); break;
    case EV_COMPASS: rc = set_compass(!s_router_hooked); break;
    case EV_REFRESH: break;
    default: return CANOPUS_UI_ERR_ARGUMENT;
    }
    if (rc && !s_busy) s_failed = 1;
    return render(ctx, ui);
}

static int32_t on_prepare(const struct canopus_context_v1 *ctx) { (void)ctx; return 0; }

static int32_t on_deactivate(const struct canopus_context_v1 *ctx)
{
    s_ctx = 0;
    set_compass(0);
    if (s_busy) finish_sequence(CANOPUS_SVC_ERR_STATE);
    int32_t result = 0;
    if (s_drv_registered) {
        result = canopus_fw_unregister_driver("/dev/ridehr");
        if (!result) s_drv_registered = 0;
    }
    if (s_ui_registered) {
        int32_t rc = ctx->ui->set_entry(ctx, 0);
        if (!rc) s_ui_registered = 0;
        else result = rc;
    }
    for (unsigned i = 0; i < TIMER_COUNT; i++) {
        if (timers[i] < 0) continue;
        int32_t rc = ctx->time->timer_destroy(ctx, timers[i]);
        if (!rc) timers[i] = -1;
        else result = rc;
    }
    return result;
}

static int32_t on_activate(const struct canopus_context_v1 *ctx)
{
    if (!ctx || !ctx->ui || !ctx->ui->set_entry || !ctx->time || !ctx->time->timer_create ||
        !ctx->time->timer_start || !ctx->time->timer_stop || !ctx->time->timer_destroy)
        return CANOPUS_SVC_ERR_UNSUPPORTED;
    if (s_ctx || s_ui_registered || s_drv_registered) return CANOPUS_SVC_ERR_BUSY;
    for (unsigned i = 0; i < TIMER_COUNT; i++)
        if (timers[i] >= 0) return CANOPUS_SVC_ERR_BUSY;

    const struct canopus_ui_entry_v1 entry = {
        sizeof(entry), "Ride + HR Cast", on_open, on_event, 0, 0, 0, 0, 0, 0,
    };
    int32_t rc;
    for (unsigned i = 0; i < TIMER_COUNT; i++) {
        rc = ctx->time->timer_create(ctx, delays[i], 0, advance, 0);
        if (rc < 0) goto fail;
        timers[i] = rc;
    }
    rc = canopus_ui_set_localized_entry(ctx, &entry, STR_ENTRY_LABEL);
    if (rc) goto fail;
    s_ui_registered = 1;
    rc = canopus_fw_register_driver("/dev/ridehr", &g_ridehr_fops, 0666u, 0);
    if (rc) goto fail;
    s_drv_registered = 1;
    s_failed = 0;
    s_ctx = ctx;
    return 0;
fail:
    on_deactivate(ctx);
    return rc;
}

static int32_t on_stop(const struct canopus_context_v1 *ctx) { return on_deactivate(ctx); }
static int32_t on_query(struct canopus_status_writer_v1 *writer) { (void)writer; return 0; }

static const struct canopus_module_descriptor_v1 s_descriptor = {
    sizeof(struct canopus_module_descriptor_v1),
    CANOPUS_ABI_MAJOR,
    CANOPUS_ABI_MINOR,
    0u,
    "ridehr",
    RIDEHR_VERSION,
    "ridehr-048",
    CANOPUS_TARGET_ID,
    on_prepare,
    on_activate,
    on_deactivate,
    on_stop,
    on_query,
    0,
    0,
};

CANOPUS_MODULE_ENTRY(s_descriptor)
