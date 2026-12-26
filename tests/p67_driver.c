/* Compile the real Supervisor platform with an in-memory two-node VFS.
 * Unrelated platform features are discarded by --gc-sections. */
#define canopus_supervisor_device_read model_control_read
#define canopus_supervisor_device_write model_control_write
#define canopus_supervisor_installer_read model_installer_read
#define canopus_supervisor_installer_write model_installer_write
#include "p67_vfs_model.h"

int canopus_supervisor_bus_dispatching(void) { return 0; }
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
    NORMAL, WRONG_BUILD, BUSY_ROLLBACK, BUSY_UNREGISTER, LOST_PATH, REMOVE_ERROR, BUSY_CONTROL_WRITE, BUSY_INSTALLER_WRITE
};

int exercise(enum scenario scenario)
{
    CHECK(canopus_p67_publish_devices() == -19);
    if (scenario == WRONG_BUILD) {
        CHECK(sup_register_device(NULL) < 0 && !registrations);
        return 0;
    }
    if (scenario >= BUSY_ROLLBACK) {
        int idx = scenario == BUSY_UNREGISTER || scenario == BUSY_INSTALLER_WRITE;
        int writer = scenario == BUSY_CONTROL_WRITE || scenario == BUSY_INSTALLER_WRITE;
        int expected = -16;
        if (scenario == BUSY_ROLLBACK) {
            race_open = fail_open = 1;
            CHECK(sup_register_device(NULL) == -16);
            fail_open = -1;
        } else {
            CHECK(!sup_register_device(NULL));
            CHECK(!canopus_p67_publish_devices());
            if (scenario == BUSY_UNREGISTER || writer) {
                CHECK(model_open(p67_paths[idx], writer ? 2 : 1) == idx + 3);
            } else if (scenario == LOST_PATH) {
                nodes[idx] = NULL;
                expected = -2;
            } else {
                fail_remove = idx;
                expected = -5;
            }
            CHECK(sup_unregister_device(NULL) == expected);
        }
        CHECK(canopus_p67_publish_devices() == -19);
        CHECK(!nodes[1 - idx]);
        if (scenario == REMOVE_ERROR) {
            CHECK(nodes[idx] == &s_fops);
            CHECK(model_open(p67_paths[idx], 1) < 0 && !handles[idx]);
        }
        else CHECK(!nodes[idx]);
        if (expected == -16) {
            CHECK(handles[idx] && model_open(p67_paths[idx], 1) == -2);
            uint32_t value = 0;
            if (writer) CHECK(canopus_fw_write(idx + 3, &value, 4) == -19);
            else CHECK(model_read(idx + 3, &value, 4) == -19);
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
    check_blocked(nodes[0]);
    check_blocked(nodes[1]);
    CHECK(!canopus_p67_publish_devices());
    CHECK(canopus_p67_publish_devices() == -19);
    uint32_t buffer = 0;
    for (int i = 0; i < 2; i++) {
        CHECK(model_open(p67_paths[i], 1) == i + 3);
        CHECK(model_read(i + 3, &buffer, 4) == i + 1);
        CHECK(canopus_fw_write(i + 3, &buffer, 4) == -1);
        CHECK(!model_close(i + 3));
        CHECK(model_open(p67_paths[i], 2) == i + 3);
        CHECK(model_read(i + 3, &buffer, 4) == -1);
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
