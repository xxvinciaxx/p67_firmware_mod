#include "p67_fd_model.h"
#include "canopus_module_entry.h"

static const struct canopus_module_descriptor_v1 descriptor = {
    .module_id = "p67.probe",
    .target_id = CANOPUS_TARGET_ID
};

int probe(void)
{
    return canopus_module_register(0, &descriptor);
}
