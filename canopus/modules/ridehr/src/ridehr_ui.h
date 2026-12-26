/* Shared semantic UI. Each target owns its navigation and HR transport. */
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

enum { EV_LAUNCH_RIDE = 1, EV_LAUNCH_LIST, EV_TOGGLE_HR, EV_REFRESH, EV_COMPASS, EV_LOCAL };

/* ---- Canopus Manager UI ---- */
static int32_t render(const struct canopus_context_v1 *ctx, struct canopus_ui_context_v1 *ui)
{
    struct canopus_ui_tree_v1 *tree = 0;
    uint32_t hr_on = is_hr_broadcast_on();
    const char *title = TR(ctx, TITLE);
    const char *status_lbl = TR(ctx, STATUS_LABEL);
    const char *status_val = s_failed ? TR(ctx, FAILED) :
        (s_busy ? TR(ctx, STARTING) : (hr_on ? TR(ctx, STATUS_ON) : TR(ctx, STATUS_OFF)));
#ifdef RIDEHR_COMPASS
    const char *compass_lbl = TR(ctx, COMPASS);
    const char *compass_hint = TR(ctx, COMPASS_HINT);
#endif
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
        launch_hint, text_len(launch_hint), EV_LAUNCH_RIDE, !s_busy && ride_available()
    };
    struct canopus_ui_action_row_props_v1 list_act = {
        sizeof(list_act), list_lbl, text_len(list_lbl),
        list_hint, text_len(list_hint), EV_LAUNCH_LIST, !s_busy
    };
    struct canopus_ui_switch_row_props_v1 toggle = {
        sizeof(toggle), sw_lbl, text_len(sw_lbl),
        sw_hint, text_len(sw_hint), EV_TOGGLE_HR, hr_on, 1u
    };
#ifdef RIDEHR_COMPASS
    struct canopus_ui_switch_row_props_v1 compass = {
        sizeof(compass), compass_lbl, text_len(compass_lbl),
        compass_hint, text_len(compass_hint), EV_COMPASS, s_router_hooked, 1u
    };
#endif
    struct canopus_ui_action_row_props_v1 refresh = {
        sizeof(refresh), ref_lbl, text_len(ref_lbl), "", 0u, EV_REFRESH, 1u
    };

#ifdef RIDEHR_LOCAL_CONTROL
    const char *local_lbl = TR(ctx, LOCAL);
    const char *local_hint = TR(ctx, LOCAL_HINT);
    struct canopus_ui_switch_row_props_v1 local = {
        sizeof(local), local_lbl, text_len(local_lbl),
        local_hint, text_len(local_hint), EV_LOCAL, local_checked(), 1u
    };
#endif
    int32_t rc = ctx->ui->tree_begin(ui, &tree);
    if (rc != CANOPUS_UI_OK) return rc;
    rc = ctx->ui->navigation_page(tree, 1u, &page);
    if (rc == CANOPUS_UI_OK) rc = ctx->ui->status_row(tree, 2u, &status);
    if (rc == CANOPUS_UI_OK) rc = ctx->ui->action_row(tree, 3u, &launch);
    if (rc == CANOPUS_UI_OK) rc = ctx->ui->action_row(tree, 4u, &list_act);
    if (rc == CANOPUS_UI_OK) rc = ctx->ui->switch_row(tree, 5u, &toggle);
    if (rc == CANOPUS_UI_OK) rc = ctx->ui->action_row(tree, 6u, &refresh);
#ifdef RIDEHR_COMPASS
    if (rc == CANOPUS_UI_OK) rc = ctx->ui->switch_row(tree, 7u, &compass);
#endif
#ifdef RIDEHR_LOCAL_CONTROL
    if (rc == CANOPUS_UI_OK) rc = ctx->ui->switch_row(tree, 8u, &local);
#endif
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
#ifdef RIDEHR_COMPASS
    case EV_COMPASS: rc = set_compass(!s_router_hooked); break;
#endif
#ifdef RIDEHR_LOCAL_CONTROL
    case EV_LOCAL: {
        if (!s_ctx || ctx != s_ctx || event->key != 8u) return CANOPUS_UI_ERR_ARGUMENT;
        if (local_allowed()) {
            revoke_local();
            return render(ctx, ui);
        }
        /* Publish permission only after a successful UI commit. A concurrent
         * deactivation clears the pending bit and cannot be undone here. */
        unsigned expected = 0;
        if (!__atomic_compare_exchange_n(&s_local, &expected, LOCAL_PENDING,
                                         0, __ATOMIC_ACQ_REL, __ATOMIC_RELAXED))
            return CANOPUS_UI_ERR_DISABLED;
        rc = render(ctx, ui);
        expected = LOCAL_PENDING;
        if (!__atomic_compare_exchange_n(&s_local, &expected, rc ? 0 : LOCAL_ALLOWED,
                                         0, __ATOMIC_RELEASE, __ATOMIC_RELAXED))
            return CANOPUS_UI_ERR_DISABLED;
        return rc;
    }
#endif
    case EV_REFRESH: break;
    default: return CANOPUS_UI_ERR_ARGUMENT;
    }
    if (rc && !s_busy) s_failed = 1;
    return render(ctx, ui);
}
