/* SPDX-License-Identifier: GPL-2.0-or-later */
#include "sector.h"
#include <assert.h>
#include <errno.h>
#include <stdio.h>
#include <string.h>

enum { WINDOW = 8192, RECORD = 1024 };
enum fault { healthy, bad_sector, disconnect_on_retry, detached, short_read };

typedef struct {
    unsigned char bytes[4 * WINDOW];
    unsigned reads, prefetches, writes;
    int64_t last_offset, fault_offset;
    size_t last_count;
    enum fault fault;
} image;

static ssize_t image_read(void *ctx, void *buf, size_t n, int64_t off)
{
    image *disk = ctx;
    assert(off >= 0 && off + (int64_t)n <= (int64_t)sizeof(disk->bytes));
    ++disk->reads;
    disk->last_offset = off;
    disk->last_count = n;
    if (disk->fault == detached) {
        errno = ENODEV;
        return -1;
    }
    if (disk->fault_offset >= off && disk->fault_offset < off + (int64_t)n) {
        if (disk->fault == bad_sector || disk->fault == disconnect_on_retry) {
            errno = EIO;
            return -1;
        }
        if (disk->fault == short_read) n /= 2;
    }
    memcpy(buf, disk->bytes + off, n);
    return (ssize_t)n;
}

static ssize_t image_prefetch(void *ctx, void *buf, size_t n, int64_t off,
                              int *retry_exact)
{
    image *disk = ctx;
    ++disk->prefetches;
    ssize_t rc = image_read(ctx, buf, n, off);
    if (rc == -1 && errno == EIO) {
        *retry_exact = 1;
        if (disk->fault == disconnect_on_retry) disk->fault = detached;
    }
    return rc;
}

static ssize_t image_write(void *ctx, const void *buf, size_t n, int64_t off)
{
    image *disk = ctx;
    assert(off >= 0 && off + (int64_t)n <= (int64_t)sizeof(disk->bytes));
    ++disk->writes;
    memcpy(disk->bytes + off, buf, n);
    return (ssize_t)n;
}

static int image_sync(void *ctx)
{
    (void)ctx;
    return 0;
}

static sector *open_image(image *disk, unsigned unit)
{
    memset(disk, 0, sizeof(*disk));
    for (size_t i = 0; i < sizeof(disk->bytes); ++i)
        disk->bytes[i] = (unsigned char)(i / 509);
    sector_ops backend = {
        .read = image_read,
        .write = image_write,
        .sync = image_sync,
        .prefetch = image_prefetch,
    };
    sector *cache = sector_open(unit, unit, sizeof(disk->bytes), backend, disk);
    assert(cache);
    return cache;
}

static void check_read_window(unsigned unit)
{
    image disk;
    sector *cache = open_image(&disk, unit);
    unsigned char buf[RECORD];
    assert(sector_read_mft(cache, buf, RECORD, WINDOW + RECORD, RECORD, WINDOW - RECORD) == RECORD);
    assert(disk.reads == 1 && disk.prefetches == 1);
    assert(disk.last_offset == WINDOW && disk.last_count == WINDOW);
    assert(memcmp(buf, disk.bytes + WINDOW + RECORD, RECORD) == 0);
    assert(sector_read_mft(cache, buf, RECORD, WINDOW + 2 * RECORD, 2 * RECORD, WINDOW - 2 * RECORD) == RECORD);
    assert(disk.reads == 1);
    assert(memcmp(buf, disk.bytes + WINDOW + 2 * RECORD, RECORD) == 0);

    /* The available run starts in the middle of the aligned window. */
    assert(sector_read_mft(cache, buf, RECORD, 2 * WINDOW + 4096, 0, 4096) == RECORD);
    assert(disk.last_offset == 2 * WINDOW + 4096 && disk.last_count <= 4096);

    /* A known uninitialized tail is never prefetched. Sector alignment can
     * still require the normal read to retrieve a partial demand sector. */
    unsigned prefetches = disk.prefetches;
    assert(sector_read_mft(cache, buf, RECORD, 3 * WINDOW, 0, RECORD) == RECORD);
    assert(disk.prefetches == prefetches && disk.last_count == (unit > RECORD ? unit : RECORD));

    unsigned char replacement[4096];
    memset(replacement, 0x5a, sizeof(replacement));
    assert(sector_write(cache, replacement, sizeof(replacement), WINDOW) == sizeof(replacement));
    assert(disk.writes == 1);
    assert(sector_read_mft(cache, buf, RECORD, WINDOW, 0, WINDOW) == RECORD);
    assert(memcmp(buf, replacement, RECORD) == 0);
    assert(sector_close(cache) == 0);
}

static void check_neighbor_error(unsigned unit)
{
    image disk;
    sector *cache = open_image(&disk, unit);
    unsigned char buf[RECORD];
    disk.fault = bad_sector;
    disk.fault_offset = WINDOW + 4096;
    assert(sector_read_mft(cache, buf, RECORD, WINDOW, 0, WINDOW) == RECORD);
    assert(disk.reads == 2 && disk.prefetches == 1);
    assert(disk.last_offset == WINDOW && disk.last_count == (unit > RECORD ? unit : RECORD));
    assert(memcmp(buf, disk.bytes + WINDOW, RECORD) == 0);
    assert(sector_get_stats(cache).error == 0);
    assert(sector_read_mft(cache, buf, RECORD, 2 * WINDOW, 0, WINDOW) == RECORD);
    assert(disk.reads == 3 && disk.prefetches == 1);
    assert(sector_read_mft(cache, buf, RECORD, disk.fault_offset, 4096, 4096) == -1);
    assert(errno == EIO && sector_get_stats(cache).valid == 0);
    assert(sector_read(cache, buf, RECORD, WINDOW) == -1 && errno == EIO);
    assert(sector_close(cache) == -1 && errno == EIO);
}

static void check_fatal(unsigned unit, enum fault fault, int error, unsigned reads)
{
    image disk;
    sector *cache = open_image(&disk, unit);
    unsigned char buf[RECORD];
    assert(sector_read(cache, buf, RECORD, 0) == RECORD);
    disk.reads = 0;
    disk.fault = fault;
    disk.fault_offset = WINDOW;
    assert(sector_read_mft(cache, buf, RECORD, WINDOW, 0, WINDOW) == -1 && errno == error);
    assert(disk.reads == reads && disk.prefetches == 1);
    assert(sector_get_stats(cache).valid == 0);
    assert(sector_write(cache, buf, RECORD, 0) == -1 && errno == error && !disk.writes);
    assert(sector_sync(cache) == -1 && errno == error);
    assert(sector_close(cache) == -1 && errno == error);
}

int main(void)
{
    const unsigned sectors[] = {512, 4096};
    for (size_t i = 0; i < sizeof(sectors) / sizeof(sectors[0]); ++i) {
        unsigned unit = sectors[i];
        check_read_window(unit);
        check_neighbor_error(unit);
        check_fatal(unit, bad_sector, EIO, 2);
        check_fatal(unit, disconnect_on_retry, ENODEV, 2);
        check_fatal(unit, short_read, EIO, 1);
        check_fatal(unit, detached, ENODEV, 1);
        printf("%u-byte sectors: prefetch, bounds, write-through, and fault handling passed\n", unit);
    }
    return 0;
}
