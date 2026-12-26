#define TRACE_BASE 0x203d0000u
#include "p67_fd_model.h"
#define RIDEHR_060_MODEL 1
#include "ridehr_060.c"
#include "canopus_runtime.h"

static unsigned hr, starts, stops, opened, type, armed, live, fail, renders;
static struct canopus_ui_entry_v1 entry;
static struct canopus_ui_context_v1 ui;
static canopus_timer_callback_t callback;
static uint32_t requested(void) { return hr; }
static int32_t request_hr(uint8_t on)
{
    if (on && fail == 1) return -5;
    hr = on;
    if (on) starts++;
    else stops++;
    return 0;
}
static int32_t open_sport(const struct sport_event *event)
{
    if (!event || !event->data || event->data->extra || event->reserved[0] ||
        event->reserved[1] || !hr) return -1;
    opened++;
    type = event->data->type;
    if (fail == 5) entry.on_pause(s_ctx, 0, 0);
    return fail == 2 ? -5 : 0;
}
const struct ridehr_platform ridehr_platform = {
    TEST_CYCLING, requested, request_hr, open_sport
};
static int32_t create(const struct canopus_context_v1 *ctx, uint32_t delay, int periodic,
                      canopus_timer_callback_t cb, void *data)
{
    if (!ctx || !delay || periodic || data || live) return -1;
    callback = cb;
    live = 1;
    return 7;
}
static int32_t start(const struct canopus_context_v1 *ctx, int32_t id)
{
    if (!ctx || id != 7 || !live || armed || fail == 3) return -5;
    armed = 1;
    return 0;
}
static int32_t cancel(const struct canopus_context_v1 *ctx, int32_t id)
{
    if (!ctx || id != 7 || !live) return -1;
    armed = 0;
    return 0;
}
static int32_t destroy(const struct canopus_context_v1 *ctx, int32_t id)
{
    if (cancel(ctx, id)) return -1;
    live = 0;
    return 0;
}
static int32_t set_entry(const struct canopus_context_v1 *ctx, const struct canopus_ui_entry_v1 *e)
{
    if (!ctx || (e && fail == 4)) return -5;
    if (e) entry = *e;
    else entry.on_open = 0;
    return 0;
}
static const struct canopus_time_obj timers = {
    .timer_create = create, .timer_start = start, .timer_stop = cancel, .timer_destroy = destroy,
};
static const struct canopus_ui_obj builder = {
    .tree_begin = canopus_ui_tree_begin, .tree_commit = canopus_ui_tree_commit,
    .tree_abort = canopus_ui_tree_abort, .navigation_page = canopus_ui_navigation_page,
    .end = canopus_ui_end, .action_row = canopus_ui_action_row, .switch_row = canopus_ui_switch_row,
    .status_row = canopus_ui_status_row, .set_entry = set_entry,
};
static const struct canopus_context_v1 ctx = {
    .struct_size = sizeof(ctx), .time = &timers, .ui = &builder,
};
static int32_t apply(void *cookie, const struct canopus_ui_snapshot_v1 *snapshot)
{
    if (cookie != &ui || snapshot->node_count != 6) return -1;
    renders++;
    return 0;
}
static const struct canopus_ui_backend_v1 backend = {
    .struct_size = sizeof(backend), .abi_major = CANOPUS_UI_ABI_MAJOR,
    .abi_minor = CANOPUS_UI_ABI_MINOR, .apply = apply,
};
static int32_t dispatch(void *cookie, const struct canopus_ui_event_v1 *e)
{
    return entry.on_event(&ctx, cookie, e, entry.user_data);
}
static int32_t click(uint32_t key, uint32_t id)
{
    const struct canopus_ui_event_v1 event = {
        .struct_size = sizeof(event), .generation = ui.committed.generation,
        .key = key, .event_id = id, .type = CANOPUS_UI_EVENT_ACTIVATE,
    };
    return canopus_ui_dispatch_event(&ui, &event);
}

#define CHECK(condition) do { if (!(condition)) return __LINE__; } while (0)
int exercise(void)
{
    TRACE->open_result = 7;
    TRACE->write_result = 40;
    canopus_module_entry(0);
    CHECK(TRACE->writes == 1 && TRACE->closes == 1 && TRACE->size == 40);
    CHECK(canopus_module_descriptor_check(&ridehr) == 0);
    CHECK(!ridehr.prepare(&ctx));
    fail = 4;
    CHECK(ridehr.activate(&ctx) < 0 && !live && !entry.on_open);
    fail = 0;
    CHECK(!ridehr.activate(&ctx) && live && entry.on_open);
    CHECK(!canopus_ui_context_init(&ui, &backend, &ui, dispatch, &ui));
    CHECK(!entry.on_open(&ctx, &ui, entry.user_data) && renders == 1);
    CHECK(click(7, EV_COMPASS) == CANOPUS_UI_ERR_ARGUMENT);
    if (!TEST_CYCLING) {
        CHECK(click(3, EV_LAUNCH_RIDE) == CANOPUS_UI_ERR_DISABLED && !hr && !armed);
    } else {
        CHECK(!click(3, EV_LAUNCH_RIDE) && armed && hr);
        CHECK(click(4, EV_LAUNCH_LIST) == CANOPUS_UI_ERR_DISABLED);
        armed = 0;
        callback(&ctx, 7, 0);
        CHECK(type == TEST_CYCLING && !s_busy && opened == 1 && hr);
        CHECK(!click(5, EV_TOGGLE_HR) && !hr);
    }
    unsigned baseline = opened;
    CHECK(!click(4, EV_LAUNCH_LIST) && armed && hr);
    CHECK(!click(5, EV_TOGGLE_HR) && !armed && !hr);
    callback(&ctx, 7, 0);
    CHECK(opened == baseline);
    CHECK(!click(4, EV_LAUNCH_LIST) && armed && hr);
    entry.on_close(&ctx, 0);
    CHECK(!armed && !hr && !s_page);
    unsigned before_close = renders;
    callback(&ctx, 7, 0);
    CHECK(opened == baseline && renders == before_close);
    CHECK(!entry.on_open(&ctx, &ui, 0));
    fail = 1;
    CHECK(!click(4, EV_LAUNCH_LIST) && s_failed && !hr && !armed);
    fail = 3;
    CHECK(!click(4, EV_LAUNCH_LIST) && s_failed && !hr && !armed);
    fail = 2;
    CHECK(!click(4, EV_LAUNCH_LIST) && armed && hr);
    armed = 0;
    callback(&ctx, 7, 0);
    CHECK(s_failed && !hr && starts == stops && opened == baseline + 1 && type == 0);
    hr = 1; /* An existing broadcast is not ours to roll back. */
    CHECK(!click(4, EV_LAUNCH_LIST) && armed);
    armed = 0;
    callback(&ctx, 7, 0);
    CHECK(s_failed && hr && starts == stops);
    fail = 5;
    CHECK(!click(4, EV_LAUNCH_LIST) && armed);
    unsigned before_pause = renders;
    armed = 0;
    callback(&ctx, 7, 0);
    CHECK(!s_failed && hr && opened == baseline + 3);
    CHECK(!s_page && renders == before_pause);
    CHECK(!entry.on_resume(&ctx, &ui, 0, 0) && renders == before_pause + 1);
    hr = 0;
    CHECK(!click(4, EV_LAUNCH_LIST) && armed && hr);
    CHECK(!ridehr.deactivate(&ctx) && !entry.on_open && !live && !hr && !armed);
    callback(&ctx, 7, 0);
    CHECK(opened == baseline + 3 && !ridehr.stop(&ctx));
    return 0;
}
