/* SPDX-License-Identifier: GPL-2.0-or-later */
#ifndef EZ_TEST_SECTOR_H
#define EZ_TEST_SECTOR_H
#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

enum { EZNTFS_SECTOR_CACHE_BYTES = 2 * 1024 * 1024 };

/* One instance owns the entire address space exclusively.
 * Callbacks return POSIX results, never call into this object, and use a
 * single endpoint throughout its lifetime. Offsets and lengths are bytes. */
typedef struct sector sector;

typedef struct {
    ssize_t (*read)(void *, void *, size_t, int64_t);
    ssize_t (*write)(void *, const void *, size_t, int64_t);
    int (*sync)(void *);
    /* Set retry_exact only when an expanded read can safely be retried at
     * the original width. Any other incomplete read is fatal. */
    ssize_t (*prefetch)(void *, void *, size_t, int64_t, int *retry_exact);
} sector_ops;

typedef struct {
    uint64_t reads, writes, syncs; /* underlying attempts */
    uint64_t hits;                 /* sectors served without backend read */
    uint64_t read_bytes, write_bytes;
    int error;                     /* first fatal error, or zero */
    unsigned valid;                /* resident sectors */
} sector_stats;

/* Sizes must be independently established by the caller. This module cannot
 * detect an incorrect but internally consistent pair or an external writer. */
sector *sector_open(unsigned logical, unsigned observed, int64_t bytes,
                    sector_ops ops, void *ctx);
ssize_t sector_read(sector *, void *, size_t, int64_t);
/* Bytes available before and from the request within its initialized run. */
ssize_t sector_read_mft(sector *, void *, size_t, int64_t, int64_t, int64_t);
ssize_t sector_write(sector *, const void *, size_t, int64_t);
int sector_sync(sector *);
int sector_abort(sector *, int error); /* detached / externally invalidated */
sector_stats sector_get_stats(sector *);
/* Call after joining all clients. No implicit sync. Unconditionally frees
 * the object and propagates latched error. Caller owns and closes ctx. */
int sector_close(sector *);
#endif
