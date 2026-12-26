/* Build against the pinned SDK and the module's generated i18n constants. */
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "canopus_services.h"

#define CANOPUS_TARGET_ID "xiaomi-band-10-pro-3.101.048"
#define CANOPUS_MODULE_ENTRY(desc)
static uint32_t hr[6];
static uintptr_t routes[6];
#define ADDR_HR_BC_CTX ((uintptr_t)hr)
#define ADDR_PAGE_ROUTER ((uintptr_t)routes)
#define ADDR_SPORT_END_CB 1u
#define ADDR_KEEP_CONN_STATE 3u

static int driver, ui, live, free_slots, fail_ui, fail_driver, fail_remove;
static int adv, stops, opens, pages, homes, forwarded;
static int fail_timer = -1, armed = -1;
static uint32_t sub_result = 1, cb_result = 2;
static uint32_t canopus_fw_evt_sub(uint32_t id, uintptr_t cb, uint32_t a, uint32_t b)
{ assert(id == 0x16001b && cb == 1 && !a && !b); return sub_result; }
static uint32_t canopus_fw_hrs_cb_reg(uint32_t ch, uintptr_t cb)
{ assert(ch == 0x15 && cb == 3); return cb_result; }
static void canopus_fw_hrs_ipc_send(const void *ptr, uint32_t a, uint32_t b)
{
    const uint32_t *msg = ptr;
    assert(!a && !b && msg[0] == 0x170015 && msg[1] == 1);
    for (int i = 2; i < 41; i++) assert(!msg[i]);
    adv++;
}
static void canopus_fw_stop_hr_bc(void) { stops++; hr[5] &= ~1u; }
static void canopus_fw_wf_launch_sport(const void *p) { assert(p); opens++; }
static int canopus_fw_register_driver(const char *path, const void *ops, uint32_t mode, void *data)
{
    assert(!strcmp(path, "/dev/ridehr") && ops && mode == 0600 && !data && ui && !driver);
    if (fail_driver) return -5;
    driver = 1;
    return 0;
}
static int canopus_fw_unregister_driver(const char *path)
{
    assert(driver && !strcmp(path, "/dev/ridehr"));
    if (fail_remove) return -16;
    driver = 0;
    return 0;
}
#include "../canopus/modules/ridehr/src/ridehr.c"

static void page(const void *raw)
{
    const struct p67_page_req *req = raw;
    assert(req->app_id == 15 && req->page_id == 6 && *(uint32_t *)req->param == 6);
    pages++;
}
static void app(const void *p) { assert(p); forwarded++; }
static void home(const void *p) { assert(p); homes++; }
static int32_t entry(const struct canopus_context_v1 *ctx, const struct canopus_ui_entry_v1 *e)
{ if (fail_ui && e) return -5; ui = !!e; return 0; }
static int32_t create(const struct canopus_context_v1 *ctx, uint32_t ms, int periodic,
                      canopus_timer_callback_t cb, void *data)
{
    assert(cb == advance && !periodic && !data && ms == delays[live]);
    if (live == free_slots) return -12;
    return 10 + live++;
}
static int32_t start(const struct canopus_context_v1 *ctx, int32_t id)
{ assert(armed == -1); if (id == fail_timer) return -5; armed = id; return 0; }
static int32_t cancel(const struct canopus_context_v1 *ctx, int32_t id)
{ assert(armed == id); armed = -1; return 0; }
static int32_t destroy(const struct canopus_context_v1 *ctx, int32_t id)
{ if (armed == id) armed = -1; live--; return 0; }
static const struct canopus_time_obj time_api = {
    .timer_create = create, .timer_start = start, .timer_stop = cancel, .timer_destroy = destroy,
};
static const struct canopus_ui_obj ui_api = {
    .tree_begin = canopus_ui_tree_begin, .tree_commit = canopus_ui_tree_commit,
    .tree_abort = canopus_ui_tree_abort, .navigation_page = canopus_ui_navigation_page,
    .end = canopus_ui_end, .action_row = canopus_ui_action_row, .switch_row = canopus_ui_switch_row,
    .status_row = canopus_ui_status_row, .set_entry = entry,
};
static const struct canopus_context_v1 ctx = { .struct_size = sizeof(ctx), .time = &time_api, .ui = &ui_api };
static struct canopus_ui_context_v1 screen;
static int fail_render;
static int32_t apply(void *cookie, const struct canopus_ui_snapshot_v1 *view)
{
    assert(cookie == &screen && view->node_count == 8 && view->nodes[7].event_id == EV_LOCAL);
    if (local_checked() && !local_allowed()) {
        assert(ridehr_open(NULL) == CANOPUS_SVC_ERR_ACCESS);
        assert(ridehr_write(NULL, "2", 1) == CANOPUS_SVC_ERR_ACCESS);
    }
    return fail_render ? CANOPUS_UI_ERR_ARGUMENT : 0;
}
static const struct canopus_ui_backend_v1 backend = {
    .struct_size = sizeof(backend), .abi_major = CANOPUS_UI_ABI_MAJOR,
    .abi_minor = CANOPUS_UI_ABI_MINOR, .apply = apply,
};
static int32_t dispatch(void *cookie, const struct canopus_ui_event_v1 *event)
{
    return on_event(&ctx, cookie, event, NULL);
}
static int toggle(unsigned key, unsigned id)
{
    struct canopus_ui_event_v1 event = {
        .struct_size = sizeof(event), .generation = screen.committed.generation,
        .key = key, .event_id = id, .type = CANOPUS_UI_EVENT_VALUE_CHANGED,
    };
    return canopus_ui_dispatch_event(&screen, &event);
}
static void tick(int stage)
{
    assert(armed == timers[stage] && armed >= 0);
    int id = armed;
    armed = -1;
    advance(&ctx, id, NULL);
}
static int cmd(const char *s) { return ridehr_write(NULL, s, strlen(s)); }
static void clean(void)
{
    assert(!live && !ui && !driver && !s_ctx && !s_busy && armed < 0);
    assert(routes[1] == (uintptr_t)page && routes[2] == (uintptr_t)app);
}
int main(void)
{
    routes[1] = (uintptr_t)page;
    routes[2] = (uintptr_t)app;
    routes[5] = (uintptr_t)home;
    for (free_slots = 0; free_slots < 4; free_slots++) {
        assert(on_activate(&ctx) == -12 && cmd("1") < 0 && !adv);
        clean();
    }
    fail_ui = 1; assert(on_activate(&ctx) < 0); clean();
    fail_ui = 0; fail_driver = 1; assert(on_activate(&ctx) < 0); clean();
    fail_driver = 0; assert(s_descriptor.activate(&ctx) == 0 && !s_router_hooked);
    assert(!canopus_ui_context_init(&screen, &backend, &screen, dispatch, &screen));
    assert(!on_open(&ctx, &screen, NULL));
    assert(!(screen.committed.nodes[7].flags & CANOPUS_UI_NODE_FLAG_CHECKED));
    assert(ridehr_open(NULL) == CANOPUS_SVC_ERR_ACCESS);
    assert(cmd("1") == CANOPUS_SVC_ERR_ACCESS && cmd("4") == CANOPUS_SVC_ERR_ACCESS);
    assert(cmd("2") == CANOPUS_SVC_ERR_ACCESS && !adv && !s_busy);
    hr[5] = 1;
    assert(cmd("0") == CANOPUS_SVC_ERR_ACCESS && hr[5] && !stops);
    assert(!toggle(5, EV_TOGGLE_HR) && !hr[5] && stops == 1);
    assert(toggle(7, EV_LOCAL) < 0 && !local_allowed());
    fail_render = 1;
    assert(toggle(8, EV_LOCAL) < 0 && !local_allowed());
    fail_render = 0;
    assert(!toggle(8, EV_LOCAL) && !ridehr_open(NULL));
    assert(screen.committed.nodes[7].flags & CANOPUS_UI_NODE_FLAG_CHECKED);
    assert(!toggle(8, EV_LOCAL) && cmd("2") == CANOPUS_SVC_ERR_ACCESS);
    assert(!ridehr_close(NULL) && !adv);
    assert(!toggle(8, EV_LOCAL));
    assert(cmd("?") < 0 && cmd("10") < 0 && !adv);
    sub_result = 0; assert(cmd("1") < 0 && !hr[5] && !adv);
    sub_result = 1; cb_result = 0; assert(cmd("2") < 0 && !hr[5] && !adv);
    cb_result = 2;
    for (int already = 0; already <= 1; already++) {
        for (int stage = 0; stage < TIMER_COUNT; stage++) {
            hr[5] = 0x80 | already;
            int old_stops = stops, old_adv = adv;
            fail_timer = timers[stage];
            int rc = launch(stage != WATCHFACE, 1);
            if (stage == HOME || stage == WATCHFACE) assert(rc < 0);
            else {
                assert(!rc);
                tick(HOME);
                if (stage == CYCLING) tick(SPORT);
            }
            assert(!s_busy && s_failed && armed < 0 && hr[5] == (0x80u | already));
            assert(adv - old_adv == !already && stops - old_stops == !already);
        }
    }
    fail_timer = -1;
    hr[5] = 0;
    assert(cmd("1") == 1 && cmd("4") < 0 && cmd("2") < 0);
    assert(cmd("0") == 1 && !s_busy && armed == -1);
    advance(&ctx, timers[WATCHFACE], NULL);
    int prior = opens;
    assert(cmd("4") == 1); tick(WATCHFACE);
    assert(!s_busy && opens == prior + 1 && !pages);
    assert(!launch(1, 1)); tick(HOME); tick(SPORT); tick(CYCLING);
    assert(!s_busy && homes && pages == 1 && is_hr_broadcast_on());
    struct p67_page_req compass = { .app_id = 0x18 };
    ((router_fn)routes[2])(&compass); assert(forwarded == 1 && !s_busy);
    assert(!set_compass(1));
    ((router_fn)routes[2])(&compass); assert(s_busy);
    ((router_fn)routes[2])(&compass); assert(forwarded == 2);
    tick(WATCHFACE); tick(CYCLING); assert(pages == 2);
    assert(cmd("0") == 1 && cmd("1") == 1);
    /* A writer already admitted must finish before resources are torn down. */
    __atomic_fetch_or(&s_local, LOCAL_WRITING, __ATOMIC_RELAXED);
    assert(cmd("0") == CANOPUS_SVC_ERR_BUSY);
    assert(on_deactivate(&ctx) == CANOPUS_SVC_ERR_BUSY && s_ctx && driver && ui);
    assert(!local_allowed() && cmd("2") == CANOPUS_SVC_ERR_ACCESS);
    __atomic_fetch_and(&s_local, ~LOCAL_WRITING, __ATOMIC_RELEASE);
    fail_remove = 1;
    assert(on_deactivate(&ctx) < 0 && driver && cmd("2") < 0 && !hr[5]);
    fail_remove = 0;
    assert(on_stop(&ctx) == 0); clean();
    assert(!on_activate(&ctx) && cmd("2") == CANOPUS_SVC_ERR_ACCESS);
    assert(!on_deactivate(&ctx)); clean();
    puts("RideHR host tests passed");
}
