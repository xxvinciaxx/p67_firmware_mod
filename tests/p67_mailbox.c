/* Exercise the real Supervisor mailbox through its registered driver callbacks.
 * The VFS is modeled and the .060 image is only used as read-only identity data. */
#include "p67_vfs_model.h"

#if CANOPUS_SUP_PLATFORM_COMPLETE
#error "Expected the frozen p67 .060 target"
#endif

static const uint32_t header = CANOPUS_TRANSPORT_V2_HEADER_SIZE;
static const uint32_t full = CANOPUS_TRANSPORT_V2_HEADER_SIZE + CANOPUS_QUERY_DEVICE_SIZE;
uint8_t requests[2][CANOPUS_TRANSPORT_V2_HEADER_SIZE];
uint8_t replies[2][CANOPUS_TRANSPORT_V2_HEADER_SIZE + CANOPUS_QUERY_DEVICE_SIZE];

#define CHECK(cond) do { if (!(cond)) return __LINE__; } while (0)
int exercise(void)
{
    struct canopus_proto_request_v1 req = {
        .magic = CANOPUS_PROTO_MAGIC, .struct_size = CANOPUS_PROTO_REQUEST_SIZE,
        .abi_major = CANOPUS_ABI_MAJOR, .abi_minor = CANOPUS_ABI_MINOR,
        .command = CANOPUS_CMD_QUERY_DEVICE
    };
    CHECK(canopus_supervisor_init(&supervisor, 1, &platform, 0) == 0);
    CHECK(sup_register_device(NULL) == 0 && registrations == 2);
    CHECK(!handles[0] && !handles[1]);
    CHECK(model_open("/dev/canopus", 1) == 3);
    CHECK(model_read(3, replies[0], full) == -1);
    CHECK(model_close(3) == 0);
    for (unsigned i = 0; i < 2; ++i) {
        /* A completed query can still report a previous operation's error. */
        if (i) supervisor.error_code = CANOPUS_SUP_ERR_LOAD;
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
        CHECK(supervisor.module_count == 0 && supervisor.loading_slot == -1);
    }
    CHECK(!handles[0] && !handles[1]);
    CHECK(sup_unregister_device(NULL) == 0);
    CHECK(removals == 2 && !invalid && !nodes[0] && !nodes[1]);
    CHECK(model_open("/dev/canopus", 1) == -2);
    CHECK(model_open("/canopus/install", 1) == -2);
    return 0;
}
