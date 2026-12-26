/* Host-only model for the openVela module status file. The registry stays empty.
 * Build with p67_procfs.py to supply the reference implementation and flags. */
#include <assert.h>
#include <stdlib.h>
#include <sys/types.h>

#define CONFIG_FS_PROCFS 1
#define FAR
#define OK 0
#define DEBUGASSERT assert
#define finfo(...) ((void)0)
#define ferr(...) ((void)0)
#define kmm_zalloc(size) calloc(1, size)
#define kmm_free free

struct procfs_file_s { int unused; };
struct file { void *f_priv; off_t f_pos; };
/* First four slots from include/nuttx/fs/procfs.h. */
struct procfs_operations {
    int (*open)(struct file *, const char *, int, mode_t);
    int (*close)(struct file *);
    ssize_t (*read)(struct file *, char *, size_t);
    ssize_t (*write)(struct file *, const char *, size_t);
};
struct module_s {
    char *modname;
    struct { void *uninitializer, *arg; unsigned nexports; } modinfo;
    void *textalloc, *dataalloc;
    size_t textsize, datasize;
};

static unsigned visits;
static int libelf_registry_foreach(int (*cb)(struct module_s *, void *), void *arg)
{
    (void)cb;
    (void)arg;
    visits++;
    return 0;
}
#define procfs_memcpy(...) (abort(), 0)
#include "mod_procfs.c"

int main(void)
{
    const struct procfs_operations *ops = &g_module_operations;
    struct file f = {0};
    char data[8];
    assert(ops->write == NULL);
    assert(ops->open(&f, "modules", O_WRONLY, 0) == -EACCES && !f.f_priv);
    assert(ops->open(&f, "modules", O_RDWR, 0) == -EACCES && !f.f_priv);
    assert(ops->open(&f, "modules", O_RDONLY, 0) == 0 && f.f_priv);
    assert(ops->read(&f, data, sizeof(data)) == 0 && visits == 1);
    assert(ops->close(&f) == 0 && !f.f_priv);
    puts("openVela reference: module status is read-only, empty registry EOF, clean close");
    return 0;
}
