/* Cortex-M33 only. No VFS, L2 or firmware hooks. Exercise the real Supervisor
 * control mailbox with two consecutive read-only QUERY_DEVICE transactions. */
#include "canopus_target_config.h"
#include "canopus_supervisor.h"
#include "canopus_supervisor_platform.h"

#if CANOPUS_SUP_PLATFORM_COMPLETE || !defined(CANOPUS_MGR_P67_4060)
#error "Expected the frozen p67 .060 target"
#endif

static struct canopus_supervisor_v1 sup;
static const struct canopus_sup_platform_v1 platform = {.target_id = CANOPUS_TARGET_ID};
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
    CHECK(canopus_supervisor_init(&sup, 1, &platform, 0) == 0);
    CHECK(canopus_supervisor_device_read(&sup, replies[0], full) == -1);
    for (unsigned i = 0; i < 2; ++i) {
        /* A completed query can still report a previous operation's error. */
        if (i) sup.error_code = CANOPUS_SUP_ERR_LOAD;
        req.request_id = i + 1;
        CHECK(canopus_transport_v2_encode_request(&req, 0, requests[i], header) == (int)header);
        CHECK(canopus_supervisor_device_write(&sup, requests[i], header) == (int)header);
        CHECK(canopus_supervisor_device_read(&sup, replies[i], full - 1) == -1);
        CHECK(canopus_supervisor_device_read(&sup, replies[i], full) == (int)full);
        struct canopus_proto_response_v1 resp;
        uint32_t opcode, offset;
        CHECK(canopus_transport_v2_decode_response(replies[i], full, &resp, &opcode, &offset) == 0);
        CHECK(opcode == req.command && resp.request_id == req.request_id);
        CHECK(resp.result_state == CANOPUS_RESULT_COMPLETED && offset == header);
        CHECK(resp.payload_size == CANOPUS_QUERY_DEVICE_SIZE);
        CHECK(sup.module_count == 0 && sup.loading_slot == -1);
    }
    return 0;
}
