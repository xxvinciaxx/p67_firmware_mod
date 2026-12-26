/* Compile the real Supervisor platform with an in-memory two-node VFS.
 * Unrelated platform features are discarded by --gc-sections. */
#include "canopus_target_config.h"
#include "canopus_veneer.h"
#include "canopus_memory.h"
#define canopus_supervisor_device_read model_control_read
#define canopus_supervisor_device_write model_control_write
#define canopus_supervisor_installer_read model_installer_read
#define canopus_supervisor_installer_write model_installer_write
#include "canopus_supervisor.h"
#ifndef CANOPUS_MGR_P67_4060
#error "Wrong target"
#endif

static int model_register(const char *, const void *, unsigned, void *);
static int model_remove(const char *);
static int model_open(const char *, int, ...);
static int model_close(int);
static int32_t canopus_fw_write(int, const void *, uint32_t);
#define canopus_fw_close model_close
#define CANOPUS_SUP_NUTTX_OPEN model_open
#define CANOPUS_SUP_NUTTX_CLOSE model_close
#define CANOPUS_SUP_REGISTER_DRIVER model_register
#define CANOPUS_SUP_UNREGISTER_DRIVER model_remove
#include "canopus_module_entry.h"
#define CANOPUS_SUP_NUTTX_READ 0
#define CANOPUS_SUP_NUTTX_WRITE canopus_fw_write
#define CANOPUS_SUP_NUTTX_ERRNO_LOCATION 0
#define CANOPUS_SUP_NUTTX_UNLINK 0
#define CANOPUS_SUP_NUTTX_RENAME 0
#define CANOPUS_SUP_INSMOD 0
#define CANOPUS_SUP_RMMOD 0
void *canopus_fw_mm_memalign_default(uint32_t, uint32_t);
void canopus_fw_mm_free_default(void *);
#include "canopus_supervisor_platform.c"

static struct canopus_supervisor_v1 supervisor;
struct canopus_supervisor_v1 *canopus_supervisor_get(void) { return &supervisor; }
int canopus_supervisor_bus_dispatching(void) { return 0; }
int canopus_sup_l2_start(void) { return 0; }

static const struct canopus_sup_platform_v1 platform = {.target_id = CANOPUS_TARGET_ID};
static const file_operations *nodes[2], *handles[2];
static const file_operations foreign;
static int fail_open = -1, fail_remove = -1, registrations, removals, invalid;
static int race_open;
static int index_of(const char *path)
{
    if (!canopus_strcmp(path, "/dev/canopus")) return 0;
    if (!canopus_strcmp(path, "/canopus/install")) return 1;
    return -1;
}
static int model_register(const char *path, const void *table, unsigned mode, void *priv)
{
    int idx = index_of(path);
    registrations++;
    if (idx < 0 || !table || mode != 0666 || priv) return -22;
    if (nodes[idx]) return -17;
    const file_operations *f = table;
    if (!f->open || !f->close || !f->read || !f->write || f->readv || f->writev) return -22;
    nodes[idx] = f;
    return 0;
}
static int model_remove(const char *path)
{
    int idx = index_of(path);
    if (idx < 0 || nodes[idx] == &foreign) { invalid++; return -1; }
    if (!nodes[idx]) return -2;
    if (idx == fail_remove) return -5;
    nodes[idx] = NULL;
    removals++;
    /* .060 unlinks the name before checking inode references. */
    return handles[idx] ? -16 : 0;
}
typedef int (*simple_fn)(void *);
typedef int32_t (*read_fn)(void *, void *, uint32_t);
typedef int32_t (*write_fn)(void *, const void *, uint32_t);
static int model_open(const char *path, int flags, ...)
{
    int i = index_of(path);
    if (i < 0 || !nodes[i]) return -2;
    if (handles[i] || (flags != 1 && flags != 2)) return -1;
    if (i == fail_open) {
        /* A client opens the control node while installer verification fails. */
        if (race_open && i == 1) (void)model_open("/dev/canopus", 1);
        return -1;
    }
    if (((simple_fn)nodes[i]->open)(NULL)) return -1;
    handles[i] = nodes[i];
    return i + 3;
}
static int model_close(int fd)
{
    const file_operations *table = handles[fd - 3];
    if (!table) return -1;
    handles[fd - 3] = NULL;
    return ((simple_fn)table->close)(NULL);
}
static int32_t canopus_fw_write(int fd, const void *data, uint32_t size)
{
    return ((write_fn)handles[fd - 3]->write)(NULL, data, size);
}
int32_t model_control_read(struct canopus_supervisor_v1 *s, void *buf, uint32_t n)
{ return s == &supervisor && buf && n ? 1 : -1; }
int32_t model_installer_read(struct canopus_supervisor_v1 *s, void *buf, uint32_t n)
{ return s == &supervisor && buf && n ? 2 : -1; }
int32_t model_control_write(struct canopus_supervisor_v1 *s, const void *buf, uint32_t n)
{ return s == &supervisor && buf && n ? 3 : -1; }
int32_t model_installer_write(struct canopus_supervisor_v1 *s, const void *buf, uint32_t n)
{ return s == &supervisor && buf && n ? 4 : -1; }

static int32_t noop(const struct canopus_context_v1 *ctx) { (void)ctx; return 0; }
static int32_t query(struct canopus_status_writer_v1 *w) { (void)w; return 0; }
static struct canopus_module_descriptor_v1 descriptor = {
    .struct_size = sizeof(descriptor), .abi_major = CANOPUS_ABI_MAJOR, .abi_minor = CANOPUS_ABI_MINOR,
    .module_id = "probe", .module_version = "1.0", .build_id = "test", .target_id = CANOPUS_TARGET_ID,
    .prepare = noop, .activate = noop, .deactivate = noop, .stop = noop, .query = query,
};

#define CHECK(cond) do { if (!(cond)) return __LINE__; } while (0)
enum scenario {
    NORMAL, WRONG_BUILD, BUSY_ROLLBACK, BUSY_UNREGISTER, LOST_PATH, REMOVE_ERROR
};

int exercise(enum scenario scenario)
{
    if (scenario == WRONG_BUILD) {
        CHECK(sup_register_device(NULL) < 0 && !registrations);
        return 0;
    }
    if (scenario >= BUSY_ROLLBACK) {
        int idx = scenario == BUSY_UNREGISTER ? 1 : 0;
        int expected = -16;
        if (scenario == BUSY_ROLLBACK) {
            race_open = fail_open = 1;
            CHECK(sup_register_device(NULL) == -16);
            fail_open = -1;
        } else {
            CHECK(!sup_register_device(NULL));
            if (scenario == BUSY_UNREGISTER) {
                CHECK(model_open("/canopus/install", 1) == 4);
            } else if (scenario == LOST_PATH) {
                nodes[idx] = NULL;
                expected = -2;
            } else {
                fail_remove = idx;
                expected = -5;
            }
            CHECK(sup_unregister_device(NULL) == expected);
        }
        CHECK(!nodes[1 - idx]);
        if (scenario == REMOVE_ERROR) CHECK(nodes[idx] == &s_fops);
        else CHECK(!nodes[idx]);
        if (expected == -16) {
            CHECK(handles[idx] && model_open(p67_paths[idx], 1) == -2);
            uint32_t value = 0;
            CHECK(((read_fn)handles[idx]->read)(NULL, &value, 4) == idx + 1);
            CHECK(!model_close(idx + 3));
        }
        /* Losing the name is not proof that all callbacks drained. */
        nodes[idx] = &foreign;
        int before = registrations;
        CHECK(sup_unregister_device(NULL) == expected);
        CHECK(sup_register_device(NULL) == expected && registrations == before);
        CHECK(!invalid && nodes[idx] == &foreign);
        return 0;
    }
    nodes[0] = &foreign;
    CHECK(sup_register_device(NULL) == -17 && !removals && nodes[0] == &foreign);
    nodes[0] = NULL;
    nodes[1] = &foreign;
    CHECK(sup_register_device(NULL) == -17 && !nodes[0] && nodes[1] == &foreign);
    nodes[1] = NULL;
    for (fail_open = 0; fail_open < 2; fail_open++) {
        CHECK(sup_register_device(NULL) < 0 && !nodes[0] && !nodes[1]);
    }
    fail_open = -1;
    CHECK(!sup_register_device(NULL) && nodes[0] && nodes[1]);
    CHECK(sup_register_device(NULL) == -17);
    uint32_t buffer = 0;
    for (int i = 0; i < 2; i++) {
        CHECK(model_open(p67_paths[i], 2) == i + 3);
        CHECK(((read_fn)handles[i]->read)(0, &buffer, 4) == i + 1);
        CHECK(canopus_fw_write(i + 3, &buffer, 4) == i + 3);
        CHECK(!model_close(i + 3));
    }
    supervisor.platform = &platform;
    supervisor.loading_slot = -1;
    supervisor.modules[0].state = CANOPUS_STATE_READY;
    canopus_memcpy(supervisor.modules[0].module_id, "probe", 6);
    CHECK(canopus_module_register(NULL, &descriptor) < 0);
    supervisor.loading_slot = 0;
    descriptor.module_id[0] = 'X';
    CHECK(canopus_module_register(NULL, &descriptor) < 0);
    descriptor.module_id[0] = 'p';
    descriptor.target_id[0] = 'X';
    CHECK(canopus_module_register(NULL, &descriptor) < 0);
    descriptor.target_id[0] = 'x';
    CHECK(!supervisor.modules[0].descriptor);
    CHECK(!canopus_module_register(NULL, &descriptor));
    CHECK(supervisor.modules[0].descriptor == &descriptor);
    CHECK(!sup_unregister_device(NULL) && !nodes[0] && !nodes[1]);
    CHECK(!sup_unregister_device(NULL) && !invalid);
    return 0;
}
