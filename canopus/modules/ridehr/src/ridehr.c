/*
 * ridehr.c — One-Tap BLE Heart Rate Broadcast + Outdoor Cycling (v1.1.0)
 * Canopus Target Module for Xiaomi Smart Band 10 Pro (3.101.048)
 *
 * v1.1.0:
 *   - Keeps the proven v1.0.4 Canopus Manager UI (go_home -> Sport root -> Cycling GO).
 *   - Registers /dev/ridehr so any Lua watchface can trigger one-tap launch:
 *       '1' = Start BLE HR Broadcast + Open Sport Root + Push Cycling GO (from watchface)
 *       '2' = Start BLE HR Broadcast only
 *       '0' = Stop BLE HR Broadcast
 *       '4' = Start BLE HR Broadcast + Open Sport List
 */
#include "canopus_module_entry.h"
#include "canopus_ui.h"
#include "canopus_strings.h"
#include "canopus_target_config.h"

#define TR(ctx, key) text_or_key(canopus_i18n_tr(ctx, STR_##key), #key)

static const char *text_or_key(const char *text, const char *key)
{
    return text[0] ? text : key;
}

static uint32_t text_len(const char *text)
{
    uint32_t n = 0u;
    while (text[n] != '\0') n++;
    return n;
}

/* ---- Hardware-verified 3.101.048 addresses ---- */
#define ADDR_HR_BC_CTX         ((uintptr_t)0x20112DFCu)
#define ADDR_PAGE_ROUTER       ((uintptr_t)0x200EB6E0u)
#define ADDR_SPORT_END_CB      (0x0C56512Cu | 1u)
#define ADDR_KEEP_CONN_STATE   (0x0C565E4Cu | 1u)
#define ADDR_STOP_HR_BC        (0x0C565FC0u | 1u)
#define ADDR_WF_LAUNCH_SPORT   (0x0C579A18u | 1u)
#define ADDR_EVT_SUB           (0x0CA41460u | 1u)
#define ADDR_HRS_CB_REG        (0x0CAA5268u | 1u)
#define ADDR_HRS_IPC_SEND      (0x0CAA52ECu | 1u)

#define SPORT_RIDE_OUTDOOR     6u
#define EVT_SPORT_END_ID       0x0016001Bu
#define IPC_HRS_CTRL_ID        0x00170015u

typedef uint32_t (*evt_sub_fn)(uint32_t evt_id, uintptr_t cb, uint32_t a2, uint32_t a3);
typedef uint32_t (*hrs_cb_reg_fn)(uint32_t ch, uintptr_t cb);
typedef void (*hrs_ipc_send_fn)(const void *msg, uint32_t a1, uint32_t a2);
typedef void (*stop_hr_bc_fn)(void);
typedef void (*wf_launch_sport_fn)(const void *evt);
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

enum { EV_LAUNCH_RIDE = 1, EV_LAUNCH_LIST, EV_TOGGLE_HR, EV_REFRESH };

static const struct canopus_context_v1 *s_ctx = 0;
static volatile uint8_t s_drv_registered = 0u;
static router_fn s_orig_start_page = (router_fn)0;
static router_fn s_orig_start_app = (router_fn)0;
static volatile uint8_t s_router_hooked = 0u;
static volatile uint8_t s_seq_state = 0u;    /* 0=idle, 1=go_home, 2=open_sport, 3=push_cycling */
static volatile uint8_t s_push_cycling = 0u;
static int32_t s_tmr_stage1 = -1;
static int32_t s_tmr_stage2 = -1;
static int32_t s_tmr_stage3 = -1;
static int32_t s_tmr_wf_open = -1;

static void zero_bytes(uint8_t *dst, uint32_t len)
{
    for (uint32_t i = 0u; i < len; i++) dst[i] = 0u;
}

static uint32_t is_hr_broadcast_on(void)
{
    volatile uint8_t *flags = (volatile uint8_t *)(ADDR_HR_BC_CTX + 0x14u);
    return ((*flags & 0x01u) != 0u) ? 1u : 0u;
}

static void start_hr_broadcast(void)
{
    volatile uint8_t  *flags    = (volatile uint8_t  *)(ADDR_HR_BC_CTX + 0x14u);
    volatile uint32_t *sub_slot = (volatile uint32_t *)(ADDR_HR_BC_CTX + 0x08u);
    volatile uint32_t *cb_slot  = (volatile uint32_t *)(ADDR_HR_BC_CTX + 0x10u);

    if ((*flags & 0x01u) == 0u) {
        *flags = (uint8_t)(*flags | 0x01u);
    }
    if (*sub_slot == 0u) {
        evt_sub_fn evt_sub = (evt_sub_fn)(uintptr_t)ADDR_EVT_SUB;
        *sub_slot = evt_sub(EVT_SPORT_END_ID, (uintptr_t)ADDR_SPORT_END_CB, 0u, 0u);
    }
    if (*cb_slot == 0u) {
        hrs_cb_reg_fn hrs_reg = (hrs_cb_reg_fn)(uintptr_t)ADDR_HRS_CB_REG;
        *cb_slot = hrs_reg(0x15u, (uintptr_t)ADDR_KEEP_CONN_STATE);
    }

    uint8_t msg[0xA4];
    zero_bytes(msg, sizeof(msg));
    *(uint32_t *)(void *)(msg + 0) = IPC_HRS_CTRL_ID;
    msg[4] = 1u; /* hrs_start_adv_to_bt */

    hrs_ipc_send_fn ipc_send = (hrs_ipc_send_fn)(uintptr_t)ADDR_HRS_IPC_SEND;
    ipc_send(msg, 0u, 0u);
}

static void stop_hr_broadcast(void)
{
    stop_hr_bc_fn stop_fn = (stop_hr_bc_fn)(uintptr_t)ADDR_STOP_HR_BC;
    stop_fn();
}

static void go_home_cleanly(void)
{
    static const char s_home_pkg[] = "com.xiaomi.miwear.home";
    struct p67_page_req req;
    zero_bytes((uint8_t *)&req, sizeof(req));
    req.pkg = s_home_pkg;

    volatile uint32_t *router = (volatile uint32_t *)ADDR_PAGE_ROUTER;
    router_fn go_home = (router_fn)(uintptr_t)router[5];
    if (go_home != (void *)0) {
        go_home(&req);
    }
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

    wf_launch_sport_fn launch_fn = (wf_launch_sport_fn)(uintptr_t)ADDR_WF_LAUNCH_SPORT;
    launch_fn(&evt);
}

static void push_outdoor_cycling_page(void)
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

    volatile uint32_t *router = (volatile uint32_t *)ADDR_PAGE_ROUTER;
    router_fn start_page = (router_fn)(uintptr_t)router[1];
    if (start_page != (void *)0) {
        start_page(&req);
    }
}

static void stage3_cb(const struct canopus_context_v1 *ctx, int32_t timer_id, void *user_data)
{
    (void)ctx;
    (void)timer_id;
    (void)user_data;
    if (s_seq_state != 3u) return;
    s_seq_state = 0u;
    push_outdoor_cycling_page();
}

static void stage2_cb(const struct canopus_context_v1 *ctx, int32_t timer_id, void *user_data)
{
    (void)timer_id;
    (void)user_data;
    if (s_seq_state != 2u) return;
    open_sport_app_root();
    if (s_push_cycling && ctx->time != 0 && s_tmr_stage3 >= 0) {
        s_seq_state = 3u;
        (void)ctx->time->timer_start(ctx, s_tmr_stage3);
    } else {
        s_seq_state = 0u;
    }
}

static void stage1_cb(const struct canopus_context_v1 *ctx, int32_t timer_id, void *user_data)
{
    (void)timer_id;
    (void)user_data;
    if (s_seq_state != 1u) return;
    go_home_cleanly();
    if (ctx->time != 0 && s_tmr_stage2 >= 0) {
        s_seq_state = 2u;
        (void)ctx->time->timer_start(ctx, s_tmr_stage2);
    } else {
        s_seq_state = 0u;
    }
}

/* From Canopus Manager UI: go_home -> Sport root -> Cycling GO */
static void start_sequence_from_manager(const struct canopus_context_v1 *ctx, uint8_t push_cycling)
{
    if (s_seq_state != 0u) return;
    s_push_cycling = push_cycling;
    start_hr_broadcast();
    if (ctx != 0 && ctx->time != 0 && s_tmr_stage1 >= 0) {
        s_seq_state = 1u;
        if (ctx->time->timer_start(ctx, s_tmr_stage1) != 0) {
            s_seq_state = 0u;
        }
    }
}

/* From Watchface (already on Home): HR broadcast -> 150ms -> Sport root -> 320ms -> Cycling GO */
static void start_sequence_from_watchface(uint8_t push_cycling)
{
    if (s_seq_state != 0u || s_ctx == 0) return;
    s_push_cycling = push_cycling;
    start_hr_broadcast();
    if (s_ctx->time != 0 && s_tmr_wf_open >= 0) {
        s_seq_state = 2u;
        if (s_ctx->time->timer_start(s_ctx, s_tmr_wf_open) != 0) {
            s_seq_state = 0u;
        }
    }
}

/* ---- RAM hooks on router[1] & router[2] for native watchface shortcut 0x11870001 ---- */
static void ridehr_start_page_hook(const void *raw_req)
{
    const struct p67_page_req *req = (const struct p67_page_req *)raw_req;
    if (req != (const void *)0 && req->app_id == 0x18u) {
        start_sequence_from_watchface(1u);
        return;
    }
    if (s_orig_start_page != (router_fn)0) {
        s_orig_start_page(raw_req);
    }
}

static void ridehr_start_app_hook(const void *raw_req)
{
    const struct p67_page_req *req = (const struct p67_page_req *)raw_req;
    if (req != (const void *)0 && req->app_id == 0x18u) {
        start_sequence_from_watchface(1u);
        return;
    }
    if (s_orig_start_app != (router_fn)0) {
        s_orig_start_app(raw_req);
    }
}

/* ---- /dev/ridehr char driver for Watchface one-tap trigger ---- */
static int ridehr_open(void *filep) { (void)filep; return 0; }
static int ridehr_close(void *filep) { (void)filep; return 0; }

static int32_t ridehr_write(void *filep, const char *buf, size_t buflen)
{
    (void)filep;
    if (buf == 0 || buflen == 0u) return 0;
    uint8_t cmd = (uint8_t)buf[0];
    if (cmd == '1') {
        start_sequence_from_watchface(1u);
    } else if (cmd == '4') {
        start_sequence_from_watchface(0u);
    } else if (cmd == '2') {
        start_hr_broadcast();
    } else if (cmd == '0') {
        stop_hr_broadcast();
    }
    return (int32_t)buflen;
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
    const char *status_val = hr_on ? (s_router_hooked ? "v1.2.1 广播开/钩子开" : "v1.2.1 广播开/钩子关") : (s_router_hooked ? "v1.2.1 广播关/钩子开" : "v1.2.1 广播关/钩子关");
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
        launch_hint, text_len(launch_hint), EV_LAUNCH_RIDE, 1u
    };
    struct canopus_ui_action_row_props_v1 list_act = {
        sizeof(list_act), list_lbl, text_len(list_lbl),
        list_hint, text_len(list_hint), EV_LAUNCH_LIST, 1u
    };
    struct canopus_ui_switch_row_props_v1 toggle = {
        sizeof(toggle), sw_lbl, text_len(sw_lbl),
        sw_hint, text_len(sw_hint), EV_TOGGLE_HR, hr_on, 1u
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
    if (event->event_id == EV_LAUNCH_RIDE) {
        start_sequence_from_manager(ctx, 1u);
    } else if (event->event_id == EV_LAUNCH_LIST) {
        start_sequence_from_manager(ctx, 0u);
    } else if (event->event_id == EV_TOGGLE_HR) {
        if (is_hr_broadcast_on()) {
            stop_hr_broadcast();
        } else {
            start_hr_broadcast();
        }
    } else if (event->event_id == EV_REFRESH) {
        /* re-render */
    } else {
        return CANOPUS_UI_ERR_ARGUMENT;
    }
    return render(ctx, ui);
}

static int32_t on_prepare(const struct canopus_context_v1 *ctx) { (void)ctx; return 0; }

static int32_t on_activate(const struct canopus_context_v1 *ctx)
{
    if (ctx->ui == 0) return -1;
    s_ctx = ctx;
    s_seq_state = 0u;
    s_tmr_stage1 = -1;
    s_tmr_stage2 = -1;
    s_tmr_stage3 = -1;
    s_tmr_wf_open = -1;
    if (ctx->time != 0) {
        s_tmr_stage1  = ctx->time->timer_create(ctx, 120u, 0, stage1_cb, (void *)0);
        s_tmr_stage2  = ctx->time->timer_create(ctx, 300u, 0, stage2_cb, (void *)0);
        s_tmr_stage3  = ctx->time->timer_create(ctx, 320u, 0, stage3_cb, (void *)0);
        s_tmr_wf_open = ctx->time->timer_create(ctx, 150u, 0, stage2_cb, (void *)0);
    }
    if (!s_drv_registered) {
        if (canopus_fw_register_driver("/dev/ridehr", &g_ridehr_fops, 0666u, (void *)0) == 0) {
            s_drv_registered = 1u;
        }
    }
    if (!s_router_hooked) {
        volatile uint32_t *router = (volatile uint32_t *)ADDR_PAGE_ROUTER;
        uint32_t cur1 = router[1];
        uint32_t cur2 = router[2];
        uint32_t h1 = (uint32_t)(uintptr_t)&ridehr_start_page_hook;
        uint32_t h2 = (uint32_t)(uintptr_t)&ridehr_start_app_hook;
        if (cur1 != 0u && cur1 != h1) {
            s_orig_start_page = (router_fn)(uintptr_t)cur1;
            router[1] = h1;
        }
        if (cur2 != 0u && cur2 != h2) {
            s_orig_start_app = (router_fn)(uintptr_t)cur2;
            router[2] = h2;
        }
        if (s_orig_start_page != (router_fn)0 || s_orig_start_app != (router_fn)0) {
            s_router_hooked = 1u;
        }
    }
    const struct canopus_ui_entry_v1 entry = {
        sizeof(entry), "Ride + HR Cast",
        on_open, on_event, 0, 0, 0, 0, 0, 0,
    };
    return canopus_ui_set_localized_entry(ctx, &entry, STR_ENTRY_LABEL);
}

static int32_t on_deactivate(const struct canopus_context_v1 *ctx)
{
    s_seq_state = 0u;
    if (s_router_hooked) {
        volatile uint32_t *router = (volatile uint32_t *)ADDR_PAGE_ROUTER;
        uint32_t h1 = (uint32_t)(uintptr_t)&ridehr_start_page_hook;
        uint32_t h2 = (uint32_t)(uintptr_t)&ridehr_start_app_hook;
        if (router[1] == h1 && s_orig_start_page != (router_fn)0) {
            router[1] = (uint32_t)(uintptr_t)s_orig_start_page;
        }
        if (router[2] == h2 && s_orig_start_app != (router_fn)0) {
            router[2] = (uint32_t)(uintptr_t)s_orig_start_app;
        }
        s_orig_start_page = (router_fn)0;
        s_orig_start_app = (router_fn)0;
        s_router_hooked = 0u;
    }
    if (s_drv_registered) {
        (void)canopus_fw_unregister_driver("/dev/ridehr");
        s_drv_registered = 0u;
    }
    if (ctx->time != 0) {
        if (s_tmr_stage1  >= 0) { (void)ctx->time->timer_destroy(ctx, s_tmr_stage1);  s_tmr_stage1  = -1; }
        if (s_tmr_stage2  >= 0) { (void)ctx->time->timer_destroy(ctx, s_tmr_stage2);  s_tmr_stage2  = -1; }
        if (s_tmr_stage3  >= 0) { (void)ctx->time->timer_destroy(ctx, s_tmr_stage3);  s_tmr_stage3  = -1; }
        if (s_tmr_wf_open >= 0) { (void)ctx->time->timer_destroy(ctx, s_tmr_wf_open); s_tmr_wf_open = -1; }
    }
    s_ctx = 0;
    if (ctx->ui != 0) {
        (void)ctx->ui->set_entry(ctx, 0);
    }
    return 0;
}

static int32_t on_stop(const struct canopus_context_v1 *ctx) { return on_deactivate(ctx); }
static int32_t on_query(struct canopus_status_writer_v1 *writer) { (void)writer; return 0; }

static const struct canopus_module_descriptor_v1 s_descriptor = {
    sizeof(struct canopus_module_descriptor_v1),
    CANOPUS_ABI_MAJOR,
    CANOPUS_ABI_MINOR,
    0u,
    "ridehr",
    "1.2.1",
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
