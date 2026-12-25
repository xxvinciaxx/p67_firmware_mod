/*
 * ridehr_048.c — Xiaomi Smart Band 10 Pro (p67cn) 3.101.048
 * One-Tap BLE Heart Rate Broadcast + Outdoor Cycling NuttX Kernel Module
 *
 * All addresses verified directly on-device via p67_048_scan.bin against
 * CONBINE_LTALM078_T3.101.048_10291234 (9/9 hit, exact delta verified).
 */
#include <stdint.h>
#include <stddef.h>

/* ---- Verified p67cn 3.101.048 Firmware Addresses (Thumb bit | 1 for code) ---- */
#define FW_VER_STR_ADDR        ((const char *)(uintptr_t)0x0C0C0810u)

#define ADDR_REGISTER_DRIVER   (0x0C1AFF60u | 1u) /* +0x00 vs 043 */
#define ADDR_LV_TIMER_CREATE   (0x1C060034u | 1u) /* +0x00 vs 043 (PSRAM) */
#define ADDR_LV_TIMER_DEL      (0x00298DE0u | 1u) /* +0x00 vs 043 (SRAM1) */

#define ADDR_HR_BC_CTX         ((uintptr_t)0x20112DFCu) /* +0x00 vs 043 */
#define ADDR_SPORT_END_CB      (0x0C56512Cu | 1u) /* +0x00 vs 043 */
#define ADDR_KEEP_CONN_STATE   (0x0C565E4Cu | 1u) /* +0x00 vs 043 */
#define ADDR_STOP_HR_BC        (0x0C565FC0u | 1u) /* +0x00 vs 043 */
#define ADDR_WF_LAUNCH_SPORT   (0x0C579A18u | 1u) /* +0x00 vs 043 */

#define ADDR_EVT_SUB           (0x0CA41460u | 1u) /* +0x10 vs 043 */
#define ADDR_HRS_CB_REG        (0x0CAA5268u | 1u) /* +0x10 vs 043 */
#define ADDR_HRS_IPC_SEND      (0x0CAA52ECu | 1u) /* +0x10 vs 043 */

#define SPORT_RIDE_OUTDOOR     6u
#define EVT_SPORT_END_ID       0x0016001Bu
#define IPC_HRS_CTRL_ID        0x00170015u

typedef void (*lv_timer_cb_t)(void *timer);
typedef void *(*lv_timer_create_fn)(lv_timer_cb_t cb, uint32_t period_ms, void *user_data);
typedef void (*lv_timer_del_fn)(void *timer);
typedef int (*register_driver_fn)(const char *path, const void *fops, uint32_t mode, void *priv);

typedef uint32_t (*evt_sub_fn)(uint32_t evt_id, uintptr_t cb, uint32_t a2, uint32_t a3);
typedef uint32_t (*hrs_cb_reg_fn)(uint32_t ch, uintptr_t cb);
typedef void (*hrs_ipc_send_fn)(const void *msg, uint32_t a1, uint32_t a2);
typedef void (*stop_hr_bc_fn)(void);
typedef void (*wf_launch_sport_fn)(const void *evt);

/* Verified 48-byte NuttX file_operations layout on p67 (file_operations.json) */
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

static volatile uint8_t g_busy = 0;

static void zero_mem(uint8_t *dst, uint32_t len) {
    for (uint32_t i = 0; i < len; i++) {
        dst[i] = 0;
    }
}

static int check_fw_048(void) {
    static const char expect[9] = "3.101.048";
    const char *ver = FW_VER_STR_ADDR;
    for (int i = 0; i < 9; i++) {
        if (ver[i] != expect[i]) {
            return 0;
        }
    }
    return 1;
}

static void do_start_hr_broadcast(void) {
    volatile uint8_t  *flags     = (volatile uint8_t  *)(ADDR_HR_BC_CTX + 0x14u);
    volatile uint32_t *sub_slot  = (volatile uint32_t *)(ADDR_HR_BC_CTX + 0x08u);
    volatile uint32_t *cb_slot   = (volatile uint32_t *)(ADDR_HR_BC_CTX + 0x10u);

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
    zero_mem(msg, sizeof(msg));
    *(uint32_t *)(void *)(msg + 0) = IPC_HRS_CTRL_ID;
    msg[4] = 1u; /* hrs_start_adv_to_bt */

    hrs_ipc_send_fn ipc_send = (hrs_ipc_send_fn)(uintptr_t)ADDR_HRS_IPC_SEND;
    ipc_send(msg, 0u, 0u);
}

static void do_stop_hr_broadcast(void) {
    stop_hr_bc_fn stop_fn = (stop_hr_bc_fn)(uintptr_t)ADDR_STOP_HR_BC;
    stop_fn();
}

/* Use page_router->start_page (0x200EB6E0 + 4) with launch_mode = 2 (PUSH)
 * instead of wf_launch_sport_cb (launch_mode = 9), so the watchface remains
 * underneath on the page stack and right-swipe exits cleanly back to watchface. */
typedef void (*page_router_start_fn)(const void *req);

struct p67_page_req {
    uint32_t reserved0;      /* +0x00 */
    uint16_t page_id;        /* +0x04 */
    uint16_t app_id;         /* +0x06 */
    uint8_t  launch_mode;    /* +0x08 */
    uint8_t  pad[3];         /* +0x09..+0x0B */
    void    *param;          /* +0x0C */
    uint32_t reserved1[7];   /* +0x10..+0x2B */
};

static void do_launch_outdoor_cycling(void) {
    uint32_t sport_param[8];
    struct p67_page_req req;
    zero_mem((uint8_t *)sport_param, sizeof(sport_param));
    zero_mem((uint8_t *)&req, sizeof(req));

    sport_param[0] = SPORT_RIDE_OUTDOOR; /* 6 = ride_outdoor */
    req.page_id = 6u;                    /* sport GO prestart page */
    req.app_id = 0x0Fu;                  /* sport app */
    req.launch_mode = 2u;                /* PUSH onto stack (swipe-back enabled) */
    req.param = (void *)sport_param;

    volatile uint32_t *router = (volatile uint32_t *)(uintptr_t)0x200EB6E0u;
    page_router_start_fn start_page = (page_router_start_fn)(uintptr_t)router[1];
    if (start_page != (void *)0) {
        start_page(&req);
    }
}

/* Second-stage timer: launch outdoor cycling 150ms after BLE HR ADV IPC */
static void ride_stage2_cb(void *timer) {
    lv_timer_del_fn tdel = (lv_timer_del_fn)(uintptr_t)ADDR_LV_TIMER_DEL;
    tdel(timer);
    do_launch_outdoor_cycling();
    g_busy = 0;
}

static void cmd_timer_cb(void *timer) {
    lv_timer_del_fn tdel = (lv_timer_del_fn)(uintptr_t)ADDR_LV_TIMER_DEL;
    lv_timer_create_fn tnew = (lv_timer_create_fn)(uintptr_t)ADDR_LV_TIMER_CREATE;
    /* Read command from static slot instead of relying on timer->user_data offset */
    uint8_t cmd = g_busy;
    tdel(timer);

    if (cmd == '1') {
        do_start_hr_broadcast();
        /* Give BT IPC 150ms before navigating to Outdoor Cycling page */
        if (tnew(ride_stage2_cb, 150u, (void *)0) == (void *)0) {
            do_launch_outdoor_cycling();
            g_busy = 0;
        }
        return;
    } else if (cmd == '2') {
        do_start_hr_broadcast();
    } else if (cmd == '0') {
        do_stop_hr_broadcast();
    } else if (cmd == '3') {
        do_launch_outdoor_cycling();
    }
    g_busy = 0;
}

static int ridehr_open(void *filep) {
    (void)filep;
    return 0;
}

static int ridehr_close(void *filep) {
    (void)filep;
    return 0;
}

static int32_t ridehr_write(void *filep, const char *buf, size_t buflen) {
    (void)filep;
    if (!buf || buflen == 0u) {
        return 0;
    }
    uint8_t cmd = (uint8_t)buf[0];
    if (cmd != '0' && cmd != '1' && cmd != '2' && cmd != '3') {
        return (int32_t)buflen;
    }
    if (g_busy != 0u) {
        return (int32_t)buflen;
    }
    g_busy = cmd;
    lv_timer_create_fn tnew = (lv_timer_create_fn)(uintptr_t)ADDR_LV_TIMER_CREATE;
    if (tnew(cmd_timer_cb, 20u, (void *)0) == (void *)0) {
        g_busy = 0;
        return -1;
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

static volatile uint8_t g_inited = 0;

static int ridehr_do_init(void) {
    if (g_inited) {
        return 0;
    }
    if (!check_fw_048()) {
        return -1;
    }
    g_inited = 1;
    register_driver_fn reg_drv = (register_driver_fn)(uintptr_t)ADDR_REGISTER_DRIVER;
    return reg_drv("/dev/ridehr", &g_ridehr_fops, 0666u, (void *)0);
}

int module_initialize(void *modinfo);
int __attribute__((used)) module_initialize(void *modinfo) {
    (void)modinfo;
    return ridehr_do_init();
}

__attribute__((constructor))
static void ridehr_ctor_init(void) {
    (void)ridehr_do_init();
}
