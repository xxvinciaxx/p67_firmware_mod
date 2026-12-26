/* Each fixture includes the real patched platform with two in-memory VFS nodes.
 * Keep open handles independent of path ownership across a busy unlink. */
#pragma once
#include "canopus_target_config.h"
#include "canopus_veneer.h"
#include "canopus_memory.h"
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
#ifdef P67_SUPERVISOR_LIFECYCLE
static int registry_open(const char *path, int flags);
static int32_t registry_read(int fd, void *data, uint32_t size);
static int registry_close(int fd);
static int registry_errno;
static int *model_errno(void) { return &registry_errno; }
#define CANOPUS_SUP_NUTTX_READ registry_read
#define CANOPUS_SUP_NUTTX_ERRNO_LOCATION model_errno
#else
#define CANOPUS_SUP_NUTTX_READ 0
#define CANOPUS_SUP_NUTTX_ERRNO_LOCATION 0
#endif
#define CANOPUS_SUP_NUTTX_WRITE canopus_fw_write
#define CANOPUS_SUP_NUTTX_UNLINK 0
#define CANOPUS_SUP_NUTTX_RENAME 0
#define CANOPUS_SUP_INSMOD 0
#define CANOPUS_SUP_RMMOD 0
void *canopus_fw_mm_memalign_default(uint32_t, uint32_t);
void canopus_fw_mm_free_default(void *);
/* Keep the real driver and registry read hooks. Other services are unavailable
 * to the offline constructor, including native loading and persistence. */
#define canopus_sup_platform unused_device_platform
#include "canopus_supervisor_platform.c"
#undef canopus_sup_platform

#ifndef P67_SUPERVISOR_LIFECYCLE
static struct canopus_supervisor_v1 supervisor;
struct canopus_supervisor_v1 *canopus_supervisor_get(void) { return &supervisor; }
static const struct canopus_sup_platform_v1 platform = {.target_id = CANOPUS_TARGET_ID};
#endif
int canopus_sup_l2_start(void) { return CANOPUS_SVC_ERR_UNSUPPORTED; }

static const file_operations *nodes[2], *handles[2];
static const file_operations foreign;
static int access_mode[2];
static int fail_open = -1, fail_remove = -1, registrations, removals, invalid;
static int race_open;
static int index_of(const char *path)
{
    if (!canopus_strcmp(path, "/dev/canopus")) return 0;
    if (!canopus_strcmp(path, "/canopus/install")) return 1;
    return -1;
}
typedef int (*simple_fn)(void *);
typedef int32_t (*read_fn)(void *, void *, uint32_t);
typedef int32_t (*write_fn)(void *, const void *, uint32_t);

/* Exercise both callbacks directly, including the installer and control
 * paths during verification when open/close must still work. */
static void check_blocked(const file_operations *f)
{
    uint32_t word = 0;
    if (((read_fn)f->read)(NULL, &word, sizeof(word)) != -19 ||
        ((write_fn)f->write)(NULL, &word, sizeof(word)) != -19) invalid++;
}

static int model_register(const char *path, const void *table, unsigned mode, void *priv)
{
    int idx = index_of(path);
    registrations++;
    if (idx < 0 || !table || mode != 0600 || priv) return -22;
    if (nodes[idx]) return -17;
    const file_operations *f = table;
    if (!f->open || !f->close || !f->read || !f->write || f->readv || f->writev) return -22;
    check_blocked(f);
    if (idx == 1) check_blocked(nodes[0]);
    nodes[idx] = f;
    return 0;
}
static int model_remove(const char *path)
{
    /* Both nodes must reject new operations before the first unlink. */
    for (int i = 0; i < 2; ++i) {
        const file_operations *f = nodes[i];
        if (!f || f == &foreign) continue;
        check_blocked(f);
        if (((simple_fn)f->open)(NULL) != -19) invalid++;
    }
    int idx = index_of(path);
    if (idx < 0 || nodes[idx] == &foreign) { invalid++; return -1; }
    if (!nodes[idx]) return -2;
    if (idx == fail_remove) return -5;
    nodes[idx] = NULL;
    removals++;
    /* .060 unlinks the name before checking inode references. */
    return handles[idx] ? -16 : 0;
}
static int model_open(const char *path, int flags, ...)
{
    int i = index_of(path);
#ifdef P67_SUPERVISOR_LIFECYCLE
    if (i < 0) return registry_open(path, flags);
#endif
    if (i < 0 || !nodes[i]) return -2;
    if (handles[i] || (flags != 1 && flags != 2)) return -1;
    if (i == fail_open) {
        /* A client opens the control node while installer verification fails. */
        if (race_open && i == 1) (void)model_open("/dev/canopus", 1);
        return -1;
    }
    if (((simple_fn)nodes[i]->open)(NULL)) return -1;
    handles[i] = nodes[i];
    access_mode[i] = flags;
    return i + 3;
}
static int model_close(int fd)
{
#ifdef P67_SUPERVISOR_LIFECYCLE
    if (fd == 5) return registry_close(fd);
#endif
    if (fd < 3 || fd > 4) return -1;
    const file_operations *table = handles[fd - 3];
    if (!table) return -1;
    handles[fd - 3] = NULL;
    access_mode[fd - 3] = 0;
    return ((simple_fn)table->close)(NULL);
}
static int32_t canopus_fw_write(int fd, const void *data, uint32_t size)
{
    if (fd < 3 || fd > 4 || access_mode[fd - 3] != 2) return -1;
    return ((write_fn)handles[fd - 3]->write)(NULL, data, size);
}
static int32_t model_read(int fd, void *data, uint32_t size)
{
    if (fd < 3 || fd > 4 || access_mode[fd - 3] != 1) return -1;
    return ((read_fn)handles[fd - 3]->read)(NULL, data, size);
}
