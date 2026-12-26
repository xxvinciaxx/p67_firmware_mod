/* Exercise the real Supervisor mailbox through its registered driver callbacks.
 * The VFS is modeled and the .060 image is only used as read-only identity data. */
#define P67_SUPERVISOR_LIFECYCLE 1
#include "p67_vfs_model.h"

#if CANOPUS_SUP_PLATFORM_COMPLETE
#error "Expected the frozen p67 .060 target"
#endif

static const uint32_t header = CANOPUS_TRANSPORT_V2_HEADER_SIZE;
static const uint32_t full = CANOPUS_TRANSPORT_V2_HEADER_SIZE + CANOPUS_QUERY_DEVICE_SIZE;
uint8_t requests[2][CANOPUS_TRANSPORT_V2_HEADER_SIZE];
uint8_t replies[2][CANOPUS_TRANSPORT_V2_HEADER_SIZE + CANOPUS_QUERY_DEVICE_SIZE];

#define CHECK(cond) do { if (!(cond)) return __LINE__; } while (0)
static int exchanges(struct canopus_supervisor_v1 *sup)
{
    struct canopus_proto_request_v1 req = {
        .magic = CANOPUS_PROTO_MAGIC, .struct_size = CANOPUS_PROTO_REQUEST_SIZE,
        .abi_major = CANOPUS_ABI_MAJOR, .abi_minor = CANOPUS_ABI_MINOR,
        .command = CANOPUS_CMD_QUERY_DEVICE
    };
    CHECK(!handles[0] && !handles[1]);
    CHECK(model_open("/dev/canopus", 1) == 3);
    CHECK(model_read(3, replies[0], full) == -1);
    CHECK(model_close(3) == 0);
    for (unsigned i = 0; i < 2; ++i) {
        /* A completed query can still report a previous operation's error. */
        if (i) sup->error_code = CANOPUS_SUP_ERR_LOAD;
        req.request_id = i + 1;
        CHECK(canopus_transport_v2_encode_request(&req, 0, requests[i], header) == (int)header);
        CHECK(model_open("/dev/canopus", 2) == 3);
        CHECK(canopus_fw_write(3, requests[i], header) == (int)header);
        CHECK(model_close(3) == 0);
        /* A control query sent to the installer must neither succeed nor
         * replace or consume the pending control reply. */
        CHECK(model_open("/canopus/install", 2) == 4);
        CHECK(canopus_fw_write(4, requests[i], header) == -1);
        CHECK(model_close(4) == 0);
        CHECK(model_open("/canopus/install", 1) == 4);
        CHECK(model_read(4, replies[i], full) == -1);
        CHECK(model_close(4) == 0);

        CHECK(model_open("/dev/canopus", 1) == 3);
        CHECK(model_read(3, replies[i], full - 1) == -1);
        CHECK(model_read(3, replies[i], full) == (int)full);
        CHECK(model_close(3) == 0);
        struct canopus_proto_response_v1 resp;
        uint32_t opcode, offset;
        CHECK(canopus_transport_v2_decode_response(replies[i], full, &resp, &opcode, &offset) == 0);
        CHECK(opcode == req.command && resp.request_id == req.request_id);
        CHECK(resp.result_state == CANOPUS_RESULT_COMPLETED && offset == header);
        CHECK(resp.payload_size == CANOPUS_QUERY_DEVICE_SIZE);
        CHECK(sup->module_count == 0 && sup->loading_slot == -1);
    }
    CHECK(!handles[0] && !handles[1]);
    return 0;
}

/* These boundaries are provided by the linker, as for a static C runtime. */
typedef void (*lifecycle_fn)(void);
extern lifecycle_fn __init_array_start[], __init_array_end[];
extern lifecycle_fn __fini_array_start[], __fini_array_end[];

enum scenario {
    FRESH, WRONG_BUILD, CONTROL_TAKEN, INSTALLER_TAKEN, VERIFY_FAILED,
    REGISTRY_IO, REGISTRY_CORRUPT, REGISTRY_ENABLED, BUSY_ROLLBACK,
    TRUNCATED, BACKUP, TEMPORARY, READ_ERROR, CLOSE_ERROR, SHORT_CLOSE_ERROR
};
static enum scenario current;
static int restores, loads;

static int load(void *cookie, uint32_t slot, const char *name, uint32_t lifecycle)
{
    (void)cookie; (void)slot; (void)name; (void)lifecycle;
    loads++;
    return -1;
}

/* Exercise the real platform reader with an in-memory file descriptor.
 * The primary, backup and temporary copies share one sequential read slot. */
static unsigned attempts, opened, closed, cursor, available;
static uint8_t contents[CANOPUS_SUP_REGISTRY_SIZE];

static int registry_open(const char *path, int flags)
{
    static const char *const paths[] = {
        CANOPUS_SUP_REGISTRY_PATH, CANOPUS_SUP_REGISTRY_BAK_PATH, CANOPUS_SUP_REGISTRY_TMP_PATH,
    };
    unsigned index = attempts++;
    if (flags != 1 || opened != closed || index >= 3 || canopus_strcmp(path, paths[index])) {
        invalid++;
        return -1;
    }
    if (!index) {
        restores++;
        if (!nodes[0] || !nodes[1] || handles[0] || handles[1]) {
            invalid++;
            return -1;
        }
        check_blocked(nodes[0]);
        check_blocked(nodes[1]);
        if (canopus_supervisor_restore_after_boot() != -1) invalid++;
        if (current == BUSY_ROLLBACK && model_open(p67_paths[0], 1) != 3) invalid++;
    }
    registry_errno = 2;
    if (current == REGISTRY_IO || current == BUSY_ROLLBACK) {
        if (!index) registry_errno = 5;
        return -1;
    }
    if (current == FRESH || (current == TEMPORARY && index < 2) ||
        (index && current != BACKUP && current != TEMPORARY)) return -1;

    static struct canopus_supervisor_v1 prior;
    prior.module_count = 1;
    prior.modules[0].state = CANOPUS_STATE_READY;
    prior.modules[0].version = 7;
    prior.modules[0].intent = CANOPUS_SUP_INTENT_ENABLED;
    canopus_memcpy(prior.modules[0].module_id, "sample", 7);
    if (canopus_supervisor_serialize_registry(&prior, contents, sizeof(contents))) invalid++;
    if (current == REGISTRY_CORRUPT) contents[0] ^= 1u;
    available = sizeof(contents);
    if (current == TRUNCATED || current == SHORT_CLOSE_ERROR || (current == BACKUP && !index)) available--;
    cursor = 0;
    opened++;
    return 5;
}

static int32_t registry_read(int fd, void *data, uint32_t size)
{
    if (fd != 5 || opened != closed + 1 || !data || !size) {
        invalid++;
        return -1;
    }
    if (current == READ_ERROR && cursor) {
        registry_errno = 5;
        return -1;
    }
    /* Force multiple short reads even on a valid file. */
    if (size > 53) size = 53;
    if (size > available - cursor) size = available - cursor;
    canopus_memcpy(data, contents + cursor, size);
    cursor += size;
    return (int32_t)size;
}

static int registry_close(int fd)
{
    if (fd != 5 || opened != closed + 1) invalid++;
    closed++;
    if (current != CLOSE_ERROR && current != SHORT_CLOSE_ERROR) return 0;
    registry_errno = 5;
    return -1;
}

const struct canopus_sup_platform_v1 canopus_sup_platform = {
    .target_id = CANOPUS_TARGET_ID,
    .register_device = sup_register_device,
    .unregister_device = sup_unregister_device,
    .restore = sup_registry_restore,
    .load_module = load,
};

int exercise(enum scenario scenario)
{
    /* A module installer cannot open either endpoint before the framework
     * starts. Only the Supervisor constructor registers these nodes. */
    CHECK(model_open("/dev/canopus", 1) == -2);
    CHECK(model_open("/canopus/install", 1) == -2);
    CHECK(!registrations && !handles[0] && !handles[1]);
    current = scenario;
    if (scenario == CONTROL_TAKEN) nodes[0] = &foreign;
    if (scenario == INSTALLER_TAKEN) nodes[1] = &foreign;
    if (scenario == VERIFY_FAILED) fail_open = 1;
    CHECK(__init_array_end - __init_array_start == 1);
    CHECK(__fini_array_end - __fini_array_start == 1);
    __init_array_start[0]();
    struct canopus_supervisor_v1 *sup = canopus_supervisor_get();
    CHECK(!invalid && !loads && sup);
    if (scenario == WRONG_BUILD) {
        CHECK(!sup->abi && !registrations && !restores);
    } else {
        CHECK(sup->abi == CANOPUS_SUP_ABI && sup->platform == &canopus_sup_platform);
        CHECK(registrations == (scenario == CONTROL_TAKEN ? 1 : 2));
        CHECK(restores == (scenario == FRESH || scenario >= REGISTRY_IO));
    }
    CHECK(opened == closed);
    if (restores) {
        unsigned copies = scenario == REGISTRY_ENABLED || scenario >= CLOSE_ERROR ? 1 :
                          scenario == BACKUP ? 2 : 3;
        CHECK(attempts == copies);
        CHECK(opened == (scenario == FRESH || scenario == REGISTRY_IO ||
                         scenario == BUSY_ROLLBACK ? 0u : scenario == BACKUP ? 2u : 1u));
    }
    if (scenario == FRESH || scenario == REGISTRY_ENABLED ||
        scenario == BACKUP || scenario == TEMPORARY) {
        CHECK(!sup->error_code && nodes[0] && nodes[1] && !removals);
        CHECK(canopus_p67_devices_ready());
        /* A repeated constructor must leave the registered instance intact. */
        __init_array_start[0]();
        CHECK(registrations == 2 && restores == 1 && !invalid && !loads);
        if (scenario == FRESH) {
            int rc = exchanges(sup);
            if (rc) return rc;
        } else {
            CHECK(sup->module_count == 1 && sup->modules[0].version == 7);
            CHECK(sup->modules[0].intent == CANOPUS_SUP_INTENT_ENABLED);
            CHECK(!canopus_strcmp((const char *)sup->modules[0].module_id, "sample"));
            CHECK(!sup->modules[0].descriptor && sup->loading_slot == -1);
        }
    } else {
        CHECK(!canopus_p67_devices_ready() && canopus_supervisor_restore_after_boot() == -1);
        CHECK(nodes[0] == (scenario == CONTROL_TAKEN ? &foreign : NULL));
        CHECK(nodes[1] == (scenario == INSTALLER_TAKEN ? &foreign : NULL));
        if (restores) {
            CHECK((int32_t)sup->error_code == CANOPUS_SUP_ERR_REGISTRY && sup->registry_restore_failed);
            CHECK(removals == 2);
        }
        if (scenario == CLOSE_ERROR || scenario == SHORT_CLOSE_ERROR) {
            CHECK((sup->flags & CANOPUS_SUP_DIAG_STAGE_MASK) == CANOPUS_SUP_REG_STAGE_RESTORE_CLOSE);
            CHECK(((sup->flags & CANOPUS_SUP_DIAG_ERRNO_MASK) >> CANOPUS_SUP_DIAG_ERRNO_SHIFT) == 5);
        }
        if (scenario == BUSY_ROLLBACK) {
            CHECK(p67_release_error == -16 && model_read(3, replies[0], full) == -19);
            CHECK(!model_close(3));
            nodes[0] = &foreign;
        }
    }
    __fini_array_start[0]();
    CHECK(!canopus_p67_devices_ready() && canopus_supervisor_restore_after_boot() == -1);
    CHECK(!invalid && !loads && !handles[0] && !handles[1]);
    CHECK(removals == (scenario == WRONG_BUILD || scenario == CONTROL_TAKEN ? 0 :
                       scenario == INSTALLER_TAKEN ? 1 : 2));
    CHECK(nodes[0] == (scenario == CONTROL_TAKEN || scenario == BUSY_ROLLBACK ? &foreign : NULL));
    CHECK(nodes[1] == (scenario == INSTALLER_TAKEN ? &foreign : NULL));
    if (!nodes[0]) CHECK(model_open(p67_paths[0], 1) == -2);
    if (!nodes[1]) CHECK(model_open(p67_paths[1], 1) == -2);
    return 0;
}
