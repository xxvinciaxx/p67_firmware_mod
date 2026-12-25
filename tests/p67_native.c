/* Only the FD boundary is modeled. Record observations in emulator RAM. */
#include <stdint.h>
#include "canopus_target_config.h"
#if CANOPUS_SUP_PLATFORM_COMPLETE || defined(CANOPUS_SUP_CUSTOM_LOADER) || defined(CANOPUS_SUP_NUTTX_OPEN)
#error "Expected the frozen p67 .060 stock modlib target without device bindings"
#endif

struct trace {
    int open_result, write_result, close_result;
    unsigned opens, writes, closes;
    const char *path;
    int flags, write_fd, close_fd;
    unsigned size;
    uint8_t frame[40];
};
#define TRACE ((volatile struct trace *)0x20000000u)
static int test_open(const char *path, int flags, ...)
{
    TRACE->opens++;
    TRACE->path = path;
    TRACE->flags = flags;
    return TRACE->open_result;
}
#define CANOPUS_SUP_NUTTX_OPEN test_open
static int32_t canopus_fw_write(int fd, const void *data, uint32_t size)
{
    TRACE->writes++;
    TRACE->write_fd = fd;
    TRACE->size = size;
    for (unsigned i = 0; i < size && i < sizeof(TRACE->frame); i++)
        TRACE->frame[i] = ((const uint8_t *)data)[i];
    return TRACE->write_result;
}
static int canopus_fw_close(int fd)
{
    TRACE->closes++;
    TRACE->close_fd = fd;
    return TRACE->close_result;
}
#include "canopus_module_entry.h"

static const struct canopus_module_descriptor_v1 descriptor = {
    .module_id = "p67.probe",
    .target_id = CANOPUS_TARGET_ID
};

int probe(void)
{
    return canopus_module_register(0, &descriptor);
}
