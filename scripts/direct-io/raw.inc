/* ezNTFS direct I/O for external NTFS media. GPL-2.0-or-later.
 * Single foreground volume, no raw pathname input, no deferred writes. */
#include "sector.h"
#include <sys/disk.h>
#include <CoreFoundation/CFDictionary.h>
#include <CoreFoundation/CFNumber.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/storage/IOStorageProtocolCharacteristics.h>
#include <inttypes.h>
#include <limits.h>
#include <os/log.h>
#include "media_watch.inc"

typedef struct {
    int fd;
    sector *cache;
    ez_session_latch session;
    io_service_t media;
    raw_watch watch;
    uint64_t id, size, unit;
    const char *bsd;
    dev_t bdev, raw;
    s64 pos;
} raw_dev;

#define RAW(dev) ((raw_dev *)((dev)->d_private))

static int parse_number(const char *name, uint64_t *dest, int hex) {
    const char *v = getenv(name);
    if (!v || !*v || (hex && strlen(v) != 16) ||
        v[strspn(v,hex?"0123456789abcdefABCDEF":"0123456789")]) return -1;
    errno=0;
    *dest = strtoull(v,NULL,hex?16:10);
    return !*dest || errno ? -1 : 0;
}

static int prop_is(io_registry_entry_t e, CFStringRef prop, uint64_t expected) {
    CFTypeRef val=IORegistryEntryCreateCFProperty(e,prop,kCFAllocatorDefault,0);
    if (!val) return 0;
    int64_t n=0;
    int ok=CFGetTypeID(val)==CFNumberGetTypeID() &&
        CFNumberGetValue(val,kCFNumberSInt64Type,&n) && n>=0 && (uint64_t)n==expected;
    CFRelease(val);
    return ok;
}

static int external_storage(io_registry_entry_t entry) {
    CFTypeRef value = IORegistryEntryCreateCFProperty(entry,
        CFSTR(kIOPropertyProtocolCharacteristicsKey), kCFAllocatorDefault, 0);
    if (!value) return 0;

    int external = 0;
    if (CFGetTypeID(value) == CFDictionaryGetTypeID()) {
        CFDictionaryRef properties = (CFDictionaryRef)value;
        CFTypeRef location = CFDictionaryGetValue(properties,
            CFSTR(kIOPropertyPhysicalInterconnectLocationKey));
        CFTypeRef transport = CFDictionaryGetValue(properties,
            CFSTR(kIOPropertyPhysicalInterconnectTypeKey));
        external = location && CFEqual(location, CFSTR(kIOPropertyExternalKey)) &&
            transport && CFGetTypeID(transport) == CFStringGetTypeID() &&
            CFStringGetLength((CFStringRef)transport) > 0 &&
            !CFEqual(transport, CFSTR("Virtual Interface"));
    }
    CFRelease(value);
    return external;
}

/* Bind to the nearest physical storage device in the media's service chain. */
static int allowed(io_registry_entry_t media) {
    io_registry_entry_t entry = media;
    IOObjectRetain(entry);
    int external = 0;
    for (int depth = 0; depth < 64; depth++) {
        if (IOObjectConformsTo(entry, "IOBlockStorageDevice")) {
            external = external_storage(entry);
            break;
        }
        io_registry_entry_t parent = 0;
        if (IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) != KERN_SUCCESS)
            break;
        IOObjectRelease(entry);
        entry = parent;
    }
    IOObjectRelease(entry);
    return external;
}

static io_service_t validated_media(raw_dev *r) {
    CFMutableDictionaryRef dict=IOBSDNameMatching(kIOMainPortDefault,0,r->bsd);
    io_service_t e=dict ? IOServiceGetMatchingService(kIOMainPortDefault,dict) : 0;
    if (!e) { errno=ENODEV; return 0; }
    uint64_t id=0;
    int ok=IOObjectConformsTo(e,"IOMedia") &&
        !IORegistryEntryGetRegistryEntryID(e,&id) && id==r->id &&
        prop_is(e,CFSTR("BSD Major"),major(r->bdev)) &&
        prop_is(e,CFSTR("BSD Minor"),minor(r->bdev)) &&
        prop_is(e,CFSTR("Size"),r->size) &&
        prop_is(e,CFSTR("Preferred Block Size"),r->unit) && allowed(e);
    if (ok) return e;
    IOObjectRelease(e);
    errno = ENODEV;
    return 0;
}

static int identity(raw_dev *r) {
    io_service_t media = validated_media(r);
    if (!media) return -1;
    IOObjectRelease(media);
    return 0;
}

static int raw_pending(raw_dev *r) {
    int error = ez_session_get(&r->session);
    if (!error) return 0;
    errno = error;
    return -1;
}

/* Called, among other places, with the sector mutex held. Only publish the
 * error here. The serialized caller propagates it and clears cache tags. */
static void raw_endpoint_error(raw_dev *r, int error) {
    ez_session_mark(&r->session, error);
}

static uint64_t from_le64(const unsigned char *p) {
    uint64_t n=0;
    for (int i=7;i>=0;i--) n=(n<<8)|p[i];
    return n;
}

static ssize_t read_endpoint(raw_dev *r, void *buf, size_t n, int64_t off,
                             int *retry_exact) {
    if (raw_pending(r)) return -1;
    ssize_t rc = pread(r->fd, buf, n, off);
    if (retry_exact && rc < 0 && errno == EIO && !identity(r) && !raw_pending(r)) {
        *retry_exact = 1;
        errno = EIO;
        return -1;
    }
    if (rc != (ssize_t)n) raw_endpoint_error(r, rc < 0 ? errno : EIO);
    int error = ez_session_get(&r->session);
    if (error) { errno = error; return -1; }
    return rc;
}

static ssize_t endpoint_read(void *ctx, void *buf, size_t n, int64_t off) {
    return read_endpoint(ctx, buf, n, off, NULL);
}

static ssize_t endpoint_prefetch(void *ctx, void *buf, size_t n, int64_t off,
                                 int *retry_exact) {
    return read_endpoint(ctx, buf, n, off, retry_exact);
}

static ssize_t endpoint_write(void *ctx,const void *buf,size_t n,int64_t off) {
    raw_dev *r = ctx;
    if (raw_pending(r)) return -1;
    ssize_t rc = pwrite(r->fd, buf, n, off);
    if (rc != (ssize_t)n) raw_endpoint_error(r, rc < 0 ? errno : EIO);
    int error = ez_session_get(&r->session);
    if (error) { errno = error; return -1; }
    return rc;
}

static int flush_device(void *ctx) {
    raw_dev *r=ctx;
    int rc = raw_pending(r) || identity(r) || raw_pending(r) ||
        fsync(r->fd) || raw_pending(r) || ioctl(r->fd, DKIOCSYNCHRONIZECACHE, NULL);
    if (rc) raw_endpoint_error(r, errno);
    int error = ez_session_get(&r->session);
    if (error) { errno = error; return -1; }
    return 0;
}

static int ezntfs_raw_open(struct ntfs_device *dev,int flags) {
    if (geteuid() != 0 || ez_fd<0 || ez_failed || ez_opened || NDevOpen(dev) ||
        (flags & O_ACCMODE)!=O_RDWR) { errno=EPERM; return -1; }
    const char *path=dev->d_name;
    if (strncmp(path,"/dev/disk",9)) { errno=EINVAL;return -1; }
    const char *suffix=path+9;
    size_t k=strspn(suffix,"0123456789");
    if (!k) { errno = EINVAL; return -1; }
    if (suffix[k] == 's') {
        const char *partition = suffix + k + 1;
        size_t digits = strspn(partition, "0123456789");
        if (!digits) { errno = EINVAL; return -1; }
        k += 1 + digits;
    }
    if (suffix[k]) { errno = EINVAL; return -1; }
    char raw[32];
    int length = snprintf(raw, sizeof(raw), "/dev/rdisk%s", suffix);
    if (length < 0 || (size_t)length >= sizeof(raw)) { errno = EINVAL; return -1; }
    raw_dev *r=calloc(1,sizeof(*r));
    if (!r) return -1;
    r->fd=-1;
    ez_session_init(&r->session);
    r->bsd=path+5;
    uint64_t serial, count;
    uint32_t unit;
    struct stat st;
    int err;
    if (parse_number("EZ_MEDIA_ID",&r->id,0) || parse_number("EZ_SIZE",&r->size,0)
        || parse_number("EZ_SECTOR",&r->unit,0) || parse_number("EZ_SERIAL",&serial,1)
        || (r->unit!=512 && r->unit!=4096) || r->size<4096
        || r->size>INT64_MAX || r->size%r->unit) goto invalid;
    if (lstat(path,&st) || !S_ISBLK(st.st_mode)) goto invalid;
    r->bdev=st.st_rdev;
    r->media = validated_media(r);
    if (!r->media) goto fail;
    if (lstat(raw,&st) || !S_ISCHR(st.st_mode) ||
        minor(st.st_rdev)!=minor(r->bdev)) goto invalid;
    r->raw=st.st_rdev;
    err = media_watch_start(&r->watch, r->media, &r->session);
    if (err) { errno = err; goto fail; }
    if (raw_pending(r) || identity(r)) goto fail;
    r->fd = open(raw, O_RDWR | O_EXLOCK | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
    if (r->fd < 0) goto fail;
    /* UNOPENED is only vouched for before acquiring a writable descriptor. */
    ez_opened = 1;
    if (fstat(r->fd, &st)) goto fail;
    if (!S_ISCHR(st.st_mode) || st.st_rdev != r->raw) goto invalid;
    if (raw_pending(r) || identity(r) || ioctl(r->fd,DKIOCGETBLOCKSIZE,&unit) ||
        raw_pending(r) || ioctl(r->fd,DKIOCGETBLOCKCOUNT,&count) || raw_pending(r))
        goto fail;
    if (unit!=r->unit || count!=r->size/r->unit) goto invalid;
    unsigned char boot[4096];
    ssize_t got = pread(r->fd, boot, unit, 0);
    if (got != unit) raw_endpoint_error(r, got < 0 ? errno : EIO);
    if (raw_pending(r)) goto fail;
    if (got!=unit || memcmp(boot+3,"NTFS    ",8) ||
        boot[510]!=0x55 || boot[511]!=0xaa || (boot[11]+(boot[12]<<8))!=unit ||
        from_le64(boot+72)!=serial || !from_le64(boot+40) ||
        from_le64(boot+40)>count) goto invalid;
    if (flush_device(r)) goto fail;
    sector_ops ops = {
        .read = endpoint_read,
        .write = endpoint_write,
        .sync = flush_device,
        .prefetch = endpoint_prefetch,
    };
    r->cache=sector_open(unit,r->unit,r->size,ops,r);
    if (!r->cache) goto fail;
    err = ez_session_commit(&r->session);
    if (err) { errno = err; goto fail; }
    dev->d_private=r;
    NDevSetBlock(dev);
    NDevSetOpen(dev);
    os_log(OS_LOG_DEFAULT, "ezNTFS direct I/O active on %{public}s, %{public}u KiB write-through cache",
           raw, EZNTFS_SECTOR_CACHE_BYTES / 1024u);
    return 0;
invalid:
    errno=EINVAL;
fail:
    err = errno;
    media_watch_stop(&r->watch);
    if (r->cache) sector_close(r->cache);
    if (r->fd >= 0) close(r->fd);
    if (r->media) IOObjectRelease(r->media);
    free(r);
    if (ez_opened) ezntfs_error();
    fprintf(stderr,"EZRAW refused errno=%d\n",err);
    errno=err;
    return -1;
}

static int raw_fail(raw_dev *r,int error) {
    int first = ez_session_mark(&r->session, error);
    sector_abort(r->cache, first);
    ezntfs_error();
    errno = first;
    return -1;
}

static int raw_commit(raw_dev *r) {
    int error = ez_session_commit(&r->session);
    return error ? raw_fail(r, error) : 0;
}

static struct ntfs_device_operations ezntfs_raw_ops;

/* The foreground driver uses fuse_loop, so the FUSE reply guard and device
 * teardown execute on the same thread. No observer access to dev or its cache. */
int ezntfs_io_begin(struct ntfs_device *dev) {
    if (dev->d_ops != &ezntfs_raw_ops) return 0;
    raw_dev *r = RAW(dev);
    return raw_pending(r) ? raw_fail(r, errno) : 0;
}

int ezntfs_io_result(struct ntfs_device *dev, int result) {
    if (dev->d_ops != &ezntfs_raw_ops) return result;
    raw_dev *r = RAW(dev);
    if (result >= 0) {
        if (raw_commit(r)) return -errno;
    } else if (raw_pending(r)) {
        raw_fail(r, errno);
        return -errno;
    }
    return result;
}

static int ezntfs_raw_sync(struct ntfs_device *dev) {
    raw_dev *r=RAW(dev);
    if (raw_pending(r) || sector_sync(r->cache)) return raw_fail(r, errno);
    if (raw_commit(r)) return -1;
    NDevClearDirty(dev);
    return 0;
}

static int ezntfs_raw_close(struct ntfs_device *dev) {
    if (!NDevOpen(dev)) { errno=EBADF; return -1; }
    raw_dev *r=RAW(dev);
    if (!ezntfs_raw_sync(dev) && identity(r))
        raw_fail(r, errno);
    media_watch_stop(&r->watch);
    if (raw_pending(r)) raw_fail(r, errno);
    if (close(r->fd)) raw_fail(r, errno);
    int err = raw_commit(r) ? errno : 0;
    if (sector_close(r->cache) && !err) err = errno;
    IOObjectRelease(r->media);
    free(r);
    dev->d_private=NULL;
    NDevClearOpen(dev);
    if (err) { ezntfs_error(); errno=err; return -1; }
    return 0;
}

static s64 ezntfs_raw_seek(struct ntfs_device *dev,s64 offset,int whence) {
    raw_dev *r=RAW(dev);
    s64 pos;
    switch(whence) {
    case SEEK_SET: pos=0;break;
    case SEEK_CUR: pos=r->pos;break;
    case SEEK_END: pos=(s64)r->size;break;
    default: errno=EINVAL;return -1;
    }
    if (offset < -pos || offset>INT64_MAX-pos) {errno=EINVAL;return -1;}
    return r->pos=pos+offset;
}

static s64 ezntfs_raw_pread(struct ntfs_device *dev,void *buf,s64 count,s64 off) {
    raw_dev *r=RAW(dev);
    if (raw_pending(r)) return raw_fail(r, errno);
    ssize_t n = sector_read(r->cache, buf, count, off);
    if (n < 0) return raw_fail(r, errno);
    if (raw_commit(r)) return -1;
    return n;
}

s64 ezntfs_mft_pread(struct ntfs_device *dev, s64 off, s64 count, void *buf,
                     s64 before, s64 remaining) {
    if (dev->d_ops != &ezntfs_raw_ops || count <= 0 || count > SSIZE_MAX || off < 0 || !buf)
        return ntfs_pread(dev, off, count, buf);
    raw_dev *r = RAW(dev);
    if (raw_pending(r)) return raw_fail(r, errno);
    ssize_t n = sector_read_mft(r->cache, buf, count, off, before, remaining);
    if (n < 0) return raw_fail(r, errno);
    if (raw_commit(r)) return -1;
    return n;
}

static s64 ezntfs_raw_pwrite(struct ntfs_device *dev,const void *buf,s64 count,s64 off) {
    raw_dev *r=RAW(dev);
    if (raw_pending(r)) return raw_fail(r, errno);
    if (ez_failed || NDevReadOnly(dev)) return raw_fail(r, EIO);
    NDevSetDirty(dev);
    ssize_t n = sector_write(r->cache, buf, count, off);
    if (n != count) return raw_fail(r, n < 0 ? errno : EIO);
    if (raw_commit(r)) return -1;
    return n;
}

static s64 ezntfs_raw_read(struct ntfs_device *dev,void *buf,s64 count) {
    s64 n=ezntfs_raw_pread(dev,buf,count,RAW(dev)->pos);
    if (n>0) RAW(dev)->pos+=n;
    return n;
}

static s64 ezntfs_raw_write(struct ntfs_device *dev,const void *buf,s64 count) {
    s64 n=ezntfs_raw_pwrite(dev,buf,count,RAW(dev)->pos);
    if (n>0) RAW(dev)->pos+=n;
    return n;
}

#include "sector.c"

static int ezntfs_raw_stat(struct ntfs_device *dev, struct stat *info) {
    return fstat(RAW(dev)->fd, info);
}

static int ezntfs_raw_ioctl(struct ntfs_device *dev, unsigned long request, void *argument) {
    return ioctl(RAW(dev)->fd, request, argument);
}

static struct ntfs_device_operations ezntfs_raw_ops = {
    .open = ezntfs_raw_open,
    .close = ezntfs_raw_close,
    .seek = ezntfs_raw_seek,
    .read = ezntfs_raw_read,
    .write = ezntfs_raw_write,
    .pread = ezntfs_raw_pread,
    .pwrite = ezntfs_raw_pwrite,
    .sync = ezntfs_raw_sync,
    .stat = ezntfs_raw_stat,
    .ioctl = ezntfs_raw_ioctl,
};

struct ntfs_device_operations *ezntfs_mount_device_ops(void) {
    /* Only the supervised driver inherits the validated external-media identity. */
    if (getenv("EZ_MEDIA_ID") && ez_fd >= 0 && geteuid() == 0)
        return &ezntfs_raw_ops;
    return &ntfs_device_unix_io_ops;
}
