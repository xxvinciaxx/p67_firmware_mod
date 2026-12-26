/* Offline p67cn .060 module. The stock services have no approved bindings. */
#include "canopus_module_entry.h"
#include "canopus_ui.h"
#include "canopus_strings.h"

#if !defined(CANOPUS_VENEER_XIAOMI_BAND_10_PRO_4_103_060_H) || !defined(RIDEHR_060_MODEL)
#error "Only build with the .060 offline test platform"
#endif

/* EVID-P67-4060-RIDEHR-001. Hand the original event to the stock sports
 * controller. Never send a hard-coded page ID. */
struct sport_payload { uint32_t type, extra; };
struct sport_event { uint32_t reserved[2]; const struct sport_payload *data; };
_Static_assert(offsetof(struct sport_event, data) == 8, "sport event payload");
_Static_assert(sizeof(struct sport_payload) == 8, "sport type and context");

struct ridehr_platform {
    uint32_t outdoor_cycling; /* 0 until independently established */
    uint32_t (*requested)(void);
    int32_t (*request_hr)(uint8_t enabled);
    /* Must consume or copy the event and payload before returning. */
    int32_t (*open_sport)(const struct sport_event *);
};
extern const struct ridehr_platform ridehr_platform;

static const struct canopus_context_v1 *s_ctx;
static uint8_t s_busy, s_failed, s_started_hr, s_registered, s_dispatching;
static int32_t s_timer = -1;
static uint32_t s_type;
/* Only valid between Manager open/resume and pause/close on the UI task. */
static struct canopus_ui_context_v1 *s_page;
static int32_t render(const struct canopus_context_v1 *, struct canopus_ui_context_v1 *);

static int ride_available(void) { return ridehr_platform.outdoor_cycling != 0; }
static uint32_t is_hr_broadcast_on(void) { return ridehr_platform.requested(); }

static int32_t finish(int32_t result)
{
    if (result && s_started_hr && is_hr_broadcast_on())
        (void)ridehr_platform.request_hr(0);
    s_started_hr = 0;
    s_failed = result != 0;
    s_busy = 0;
    return result;
}

static void advance(const struct canopus_context_v1 *ctx, int32_t id, void *data)
{
    (void)data;
    if (!s_ctx || ctx != s_ctx || !s_busy || id != s_timer) return;
    const struct sport_payload payload = { s_type, 0 };
    const struct sport_event event = { {0, 0}, &payload };
    struct canopus_ui_context_v1 *page = s_page;
    s_dispatching = 1;
    int32_t rc = page && is_hr_broadcast_on() ? ridehr_platform.open_sport(&event)
                                             : CANOPUS_SVC_ERR_STATE;
    s_dispatching = 0;
    finish(rc);
    /* open_sport may synchronously revoke this page. */
    if (page && page == s_page && ctx == s_ctx) (void)render(ctx, page);
}

static int32_t launch(uint8_t from_manager, uint8_t cycling)
{
    if (!s_ctx) return CANOPUS_SVC_ERR_STATE;
    if (s_busy) return CANOPUS_SVC_ERR_BUSY;
    if (!from_manager || (cycling && !ride_available())) return CANOPUS_SVC_ERR_UNSUPPORTED;
    s_type = cycling ? ridehr_platform.outdoor_cycling : 0;
    s_busy = 1;
    s_failed = 0;
    if (!is_hr_broadcast_on()) {
        int32_t rc = ridehr_platform.request_hr(1);
        if (rc) return finish(rc);
        s_started_hr = 1;
    }
    /* Defer navigation until the Manager event transaction has returned. */
    int32_t rc = s_ctx->time->timer_start(s_ctx, s_timer);
    return rc ? finish(rc) : 0;
}

static int32_t set_hr(uint8_t enabled)
{
    if (!s_ctx) return CANOPUS_SVC_ERR_STATE;
    if (s_busy) {
        if (enabled) return CANOPUS_SVC_ERR_BUSY;
        int32_t rc = s_ctx->time->timer_stop(s_ctx, s_timer);
        if (rc) return rc;
        finish(0);
    }
    int32_t rc = is_hr_broadcast_on() != enabled ? ridehr_platform.request_hr(enabled) : 0;
    s_failed = rc != 0;
    return rc;
}

#include "ridehr_ui.h"

static int32_t show(const struct canopus_context_v1 *ctx, struct canopus_ui_context_v1 *ui,
                    void *data)
{
    if (!s_ctx || ctx != s_ctx) return CANOPUS_SVC_ERR_STATE;
    s_page = ui;
    int32_t rc = on_open(ctx, ui, data);
    if (rc) s_page = 0;
    return rc;
}

static int32_t resume(const struct canopus_context_v1 *ctx, struct canopus_ui_context_v1 *ui,
                      uint32_t route, void *data)
{
    (void)route;
    return show(ctx, ui, data);
}

static void hide(const struct canopus_context_v1 *ctx, void *data)
{
    (void)data;
    if (!s_ctx || s_ctx != ctx) return;
    s_page = 0;
    /* Back before dispatch cancels the request. A synchronous pause from
     * the stock launch itself is expected and must not stop the cast. */
    if (s_busy && !s_dispatching) {
        (void)ctx->time->timer_stop(ctx, s_timer);
        finish(CANOPUS_SVC_ERR_STATE);
    }
}

static void suspend(const struct canopus_context_v1 *ctx, uint32_t route, void *data)
{
    (void)route;
    hide(ctx, data);
}

static int32_t deactivate(const struct canopus_context_v1 *ctx)
{
    if (!ctx || (s_ctx && ctx != s_ctx)) return CANOPUS_SVC_ERR_STATE;
    s_page = 0;
    s_ctx = 0;
    if (s_busy) finish(CANOPUS_SVC_ERR_STATE);
    int32_t result = 0;
    if (s_registered) {
        result = ctx->ui->set_entry(ctx, 0);
        if (!result) s_registered = 0;
    }
    if (s_timer >= 0) {
        int32_t rc = ctx->time->timer_destroy(ctx, s_timer);
        if (rc) result = rc;
        else s_timer = -1;
    }
    return result;
}

static int32_t activate(const struct canopus_context_v1 *ctx)
{
    if (s_ctx || s_registered || s_timer >= 0) return CANOPUS_SVC_ERR_BUSY;
    if (!ctx || !ctx->time || !ctx->ui || !ctx->ui->set_entry ||
        !ctx->time->timer_create || !ctx->time->timer_start || !ctx->time->timer_stop ||
        !ctx->time->timer_destroy || !ridehr_platform.requested ||
        !ridehr_platform.request_hr || !ridehr_platform.open_sport)
        return CANOPUS_SVC_ERR_UNSUPPORTED;
    const struct canopus_ui_entry_v1 entry = {
        .struct_size = sizeof(entry), .label = "Ride + HR Cast",
        .on_open = show, .on_event = on_event, .on_close = hide,
        .on_resume = resume, .on_pause = suspend,
    };
    s_timer = ctx->time->timer_create(ctx, 1, 0, advance, 0);
    if (s_timer < 0) return s_timer;
    int32_t rc = canopus_ui_set_localized_entry(ctx, &entry, STR_ENTRY_LABEL);
    if (rc) {
        deactivate(ctx);
        return rc;
    }
    s_ctx = ctx;
    s_registered = 1;
    s_failed = 0;
    return 0;
}

static int32_t prepare(const struct canopus_context_v1 *ctx)
{
    return ctx && canopus_identity_guard() == 0 ? 0 : CANOPUS_SVC_ERR_STATE;
}

static int32_t query(struct canopus_status_writer_v1 *writer)
{
    (void)writer;
    return 0;
}

static const struct canopus_module_descriptor_v1 ridehr = {
    .struct_size = sizeof(ridehr), .abi_major = CANOPUS_ABI_MAJOR, .abi_minor = CANOPUS_ABI_MINOR,
    .module_id = "ridehr", .module_version = "1.3.0", .build_id = "ridehr-060-model",
    .target_id = CANOPUS_TARGET_ID, .prepare = prepare, .activate = activate, .deactivate = deactivate,
    .stop = deactivate, .query = query,
};
CANOPUS_MODULE_ENTRY(ridehr)
