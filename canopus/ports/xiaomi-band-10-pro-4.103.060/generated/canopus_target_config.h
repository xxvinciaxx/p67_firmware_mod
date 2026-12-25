#ifndef CANOPUS_TARGET_CONFIG_H
#define CANOPUS_TARGET_CONFIG_H

#include <stdint.h>

#define CANOPUS_TARGET_ID "xiaomi-band-10-pro-4.103.060"
#define CANOPUS_TARGET_DEVICE_MODEL "Xiaomi Band 10 Pro"
#define CANOPUS_TARGET_FIRMWARE_VERSION "4.103.060"
#define CANOPUS_TARGET_FIRMWARE_BUILD \
    "CONBINE_LTALM078_T4.103.060"
#define CANOPUS_SUP_PLATFORM_COMPLETE 0
#define CANOPUS_SUP_CUSTOM_LOADER 1

/* Platform ABI incomplete: firmware call macros are withheld. */
#define CANOPUS_SUP_TARGET_ID CANOPUS_TARGET_ID
#define CANOPUS_SUP_FIRMWARE_SHA256_BYTES \
    { 0xb9, 0x50, 0x6f, 0x02, 0x2a, 0x33, 0xfc, 0x54, \
      0xcc, 0x62, 0xaf, 0x04, 0x58, 0xae, 0x7f, 0x13, \
      0x0e, 0x7b, 0x84, 0xf9, 0xe8, 0x00, 0xd3, 0xe4, \
      0x12, 0x79, 0xac, 0x5c, 0x52, 0xcf, 0xfa, 0x2f }

#endif
