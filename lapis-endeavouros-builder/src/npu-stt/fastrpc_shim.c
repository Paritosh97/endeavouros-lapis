#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>

struct fastrpc_req_mmap {
    int32_t fd;
    uint32_t flags;
    uint64_t vaddrin;
    uint64_t size;
    uint64_t vaddrout;
};

struct fastrpc_mem_map {
    int32_t version;
    int32_t fd;
    int32_t offset;
    uint32_t flags;
    uint64_t vaddrin;
    uint64_t length;
    uint64_t vaddrout;
    int32_t attrs;
    int32_t reserved[4];
};

struct fastrpc_req_munmap {
    uint64_t vaddrout;
    uint64_t size;
};

struct fastrpc_mem_unmap {
    int32_t version;
    int32_t fd;
    uint64_t vaddr;
    uint64_t length;
    int32_t reserved[5];
};

#define MY_FASTRPC_IOCTL_MMAP      _IOWR('R', 6, struct fastrpc_req_mmap)
#define MY_FASTRPC_IOCTL_MUNMAP    _IOWR('R', 7, struct fastrpc_req_munmap)
#define MY_FASTRPC_IOCTL_MEM_MAP   _IOWR('R', 10, struct fastrpc_mem_map)
#define MY_FASTRPC_IOCTL_MEM_UNMAP _IOWR('R', 11, struct fastrpc_mem_unmap)

#define MAX_MAPS 128

struct tracked_map {
    int used;
    int dev_fd;
    int buf_fd;
    uint64_t vaddrout;
    uint64_t size;
};

static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static struct tracked_map g_maps[MAX_MAPS];
static int (*real_ioctl)(int, unsigned long, ...) = NULL;

static void record_map(int dev_fd, int buf_fd, uint64_t vaddrout, uint64_t size) {
    pthread_mutex_lock(&g_lock);
    for (int i = 0; i < MAX_MAPS; i++) {
        if (!g_maps[i].used) {
            g_maps[i].used = 1;
            g_maps[i].dev_fd = dev_fd;
            g_maps[i].buf_fd = buf_fd;
            g_maps[i].vaddrout = vaddrout;
            g_maps[i].size = size;
            break;
        }
    }
    pthread_mutex_unlock(&g_lock);
}

static int take_map(int dev_fd, uint64_t vaddrout, int* out_buf_fd, uint64_t* out_size) {
    int found = 0;
    pthread_mutex_lock(&g_lock);
    for (int i = 0; i < MAX_MAPS; i++) {
        if (g_maps[i].used && g_maps[i].dev_fd == dev_fd && g_maps[i].vaddrout == vaddrout) {
            *out_buf_fd = g_maps[i].buf_fd;
            *out_size = g_maps[i].size;
            g_maps[i].used = 0;
            found = 1;
            break;
        }
    }
    pthread_mutex_unlock(&g_lock);
    return found;
}

int ioctl(int fd, unsigned long request, ...) {
    if (!real_ioctl) {
        real_ioctl = dlsym(RTLD_NEXT, "ioctl");
    }
    va_list ap;
    va_start(ap, request);
    void* arg = va_arg(ap, void*);
    va_end(ap);

    if (request == MY_FASTRPC_IOCTL_MMAP && arg) {
        struct fastrpc_req_mmap* req = (struct fastrpc_req_mmap*)arg;
        if (req->flags == 0x1000 && req->vaddrin != 0 && req->fd >= 0) {
            struct fastrpc_mem_map mm;
            memset(&mm, 0, sizeof(mm));
            mm.fd = req->fd;
            mm.offset = 0;
            mm.flags = req->flags;
            mm.vaddrin = req->vaddrin;
            mm.length = req->size;
            int rc = real_ioctl(fd, MY_FASTRPC_IOCTL_MEM_MAP, &mm);
            if (rc == 0) {
                req->vaddrout = mm.vaddrout;
                record_map(fd, req->fd, mm.vaddrout, req->size);
            }
            return rc;
        }
    } else if (request == MY_FASTRPC_IOCTL_MUNMAP && arg) {
        struct fastrpc_req_munmap* req = (struct fastrpc_req_munmap*)arg;
        int buf_fd = -1;
        uint64_t size = 0;
        if (take_map(fd, req->vaddrout, &buf_fd, &size)) {
            struct fastrpc_mem_unmap mu;
            memset(&mu, 0, sizeof(mu));
            mu.fd = buf_fd;
            mu.vaddr = req->vaddrout;
            mu.length = size;
            return real_ioctl(fd, MY_FASTRPC_IOCTL_MEM_UNMAP, &mu);
        }
    }
    return real_ioctl(fd, request, arg);
}
