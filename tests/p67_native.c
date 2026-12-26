#include <stddef.h>
#include "p67_fd_model.h"
#include "canopus_module_entry.h"

/* Cross-check the native widths compared by the watchface data test. */
_Static_assert(sizeof(unsigned int) == 4 && sizeof(unsigned long) == 4 &&
               sizeof(size_t) == 4, "unexpected .060 integer widths");
_Static_assert(sizeof(struct canopus_module_registration_v1) == 40, "CMR1 layout");

static const struct canopus_module_descriptor_v1 descriptor = {
    .module_id = "p67.probe",
    .target_id = CANOPUS_TARGET_ID
};

int probe(void)
{
    return canopus_module_register(0, &descriptor);
}
