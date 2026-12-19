/* SPDX-License-Identifier: GPL-2.0-or-later */
#include "sector.h"
#include <errno.h>
#include <limits.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

enum { SMALL = 16384, MAX_SECTOR = 4096, MFT_WINDOW = 8192,
       MAX_IO = 16*1024*1024 };

struct sector {
    sector_ops ops;
    void *ctx;
    int64_t bytes;
    unsigned unit, slots;
    int mft_prefetch_disabled;
    pthread_mutex_t lock;
    sector_stats stats;
    int64_t tag[EZNTFS_SECTOR_CACHE_BYTES / 512];
    unsigned char cache[EZNTFS_SECTOR_CACHE_BYTES];
};

sector *sector_open(unsigned logical, unsigned observed, int64_t bytes,
                    sector_ops ops, void *ctx)
{
    if ((logical != 512 && logical != 4096) || logical != observed ||
        bytes <= 0 || bytes % logical || !ops.read || !ops.write || !ops.sync) {
        errno = EINVAL;
        return NULL;
    }
    sector *s = calloc(1, sizeof(*s));
    if (!s) return NULL;
    int err = pthread_mutex_init(&s->lock, NULL);
    if (err) {
        free(s);
        errno = err;
        return NULL;
    }
    s->ops = ops;
    s->ctx = ctx;
    s->bytes = bytes;
    s->unit = logical;
    s->slots = EZNTFS_SECTOR_CACHE_BYTES / logical;
    for (unsigned i = 0; i < s->slots; ++i) s->tag[i] = -1;
    return s;
}

/* All internal operations, including the complete read-modify-write, run
 * under one per-volume mutex. Never retry an ambiguous write. */
static int fail(sector *s, int err)
{
    if (!s->stats.error) {
        s->stats.error = err > 0 ? err : EIO;
        for (unsigned i = 0; i < s->slots; ++i) s->tag[i] = -1;
    }
    errno = s->stats.error;
    return -1;
}

/* Direct-mapped, full offset tags. The larger working set retains small
 * metadata reads across a directory walk. Streaming reads bypass it. */
static unsigned slot(sector *s, int64_t off)
{
    return (unsigned)(off % EZNTFS_SECTOR_CACHE_BYTES) / s->unit;
}

static int cached_read(sector *s, unsigned char *buf, size_t n, int64_t off)
{
    for (size_t i = 0; i < n; i += s->unit) {
        int64_t pos = off + (int64_t)i;
        unsigned k = slot(s, pos);
        if (s->tag[k] != pos) return 0;
        memcpy(buf + i, s->cache + k*s->unit, s->unit);
    }
    s->stats.hits += n / s->unit;
    return 1;
}

static void cache_store(sector *s, const unsigned char *buf, size_t n, int64_t off)
{
    for (size_t i = 0; i < n; i += s->unit) {
        int64_t pos = off + (int64_t)i;
        unsigned k = slot(s, pos);
        memcpy(s->cache + k*s->unit, buf + i, s->unit);
        s->tag[k] = pos;
    }
}

static int aligned(sector *s, int writing, unsigned char *buf,
                   size_t n, int64_t off)
{
    int small = n <= SMALL + MAX_SECTOR;
    if (!writing && small && cached_read(s, buf, n, off)) return 0;
    ssize_t rc;
    errno = 0;
    if (writing) {
        s->stats.writes++;
        rc = s->ops.write(s->ctx, buf, n, off);
        if (rc > 0) s->stats.write_bytes += (uint64_t)rc;
    } else {
        s->stats.reads++;
        rc = s->ops.read(s->ctx, buf, n, off);
        if (rc > 0) s->stats.read_bytes += (uint64_t)rc;
    }
    if (rc != (ssize_t)n) return fail(s, rc < 0 ? errno : EIO);
    if (small) {
        cache_store(s, buf, n, off);
    } else if (writing) {
        /* A shorter write can affect only the slots it maps to. Keep any
         * unrelated sector that happens to share one of those slots. */
        unsigned first = n >= EZNTFS_SECTOR_CACHE_BYTES ? 0 : slot(s, off);
        unsigned count = n >= EZNTFS_SECTOR_CACHE_BYTES ? s->slots : (unsigned)(n / s->unit);
        for (unsigned i = 0; i < count; ++i) {
            unsigned k = (first + i) & (s->slots - 1);
            if (s->tag[k] >= off && s->tag[k] < off + (int64_t)n)
                s->tag[k] = -1;
        }
    }
    return 0;
}

/* For a small unaligned write only the first and/or last sector need
 * preservation. A failed preservation read prevents this write. */
static int partial(sector *s, int writing, unsigned char *buf,
                   size_t n, int64_t off)
{
    unsigned char tmp[SMALL + MAX_SECTOR];
    unsigned u = s->unit;
    size_t head = (size_t)(off % u);
    size_t len = (head + n + u - 1) / u * u;
    off -= (int64_t)head;
    if (!writing) {
        if (aligned(s, 0, tmp, len, off)) return -1;
        memcpy(buf, tmp + head, n);
        return 0;
    }
    if (head && aligned(s, 0, tmp, u, off)) return -1;
    if (head + n < len && (!head || len > u) &&
        aligned(s, 0, tmp + len - u, u, off + (int64_t)len - u)) return -1;
    memcpy(tmp + head, buf, n);
    return aligned(s, 1, tmp, len, off);
}

static ssize_t transfer(sector *s, int writing, unsigned char *buf,
                        size_t n, int64_t off)
{
    if (s->stats.error) return fail(s, s->stats.error);
    if (off < 0 || n > SSIZE_MAX || (n && !buf) ||
        (writing && (off > s->bytes || (int64_t)n > s->bytes - off))) {
        errno = EINVAL;
        return -1;
    }
    if (off >= s->bytes) return 0;
    if ((int64_t)n > s->bytes - off) n = (size_t)(s->bytes - off);
    size_t left = n;
    while (left) {
        size_t head = (size_t)(off % s->unit);
        size_t chunk;
        if (head || (left <= SMALL && left % s->unit)) {
            chunk = left <= SMALL ? left : s->unit - head;
            if (partial(s, writing, buf, chunk, off)) return -1;
        } else {
            chunk = left > MAX_IO ? MAX_IO : left - left % s->unit;
            if (aligned(s, writing, buf, chunk, off)) return -1;
        }
        off += (int64_t)chunk;
        buf += chunk;
        left -= chunk;
    }
    return (ssize_t)n;
}

ssize_t sector_read(sector *s, void *buf, size_t n, int64_t off)
{
    pthread_mutex_lock(&s->lock);
    ssize_t rc = transfer(s, 0, buf, n, off);
    pthread_mutex_unlock(&s->lock);
    return rc;
}

static ssize_t read_mft(sector *s, void *buf, size_t n, int64_t off,
                        int64_t before, int64_t remaining)
{
    if (s->stats.error || !s->ops.prefetch || s->mft_prefetch_disabled ||
        !buf || !n || n >= MFT_WINDOW || off < 0 || off >= s->bytes ||
        before < 0 || remaining < (int64_t)n || (int64_t)n > s->bytes - off)
        return transfer(s, 0, buf, n, off);

    int64_t lead = off % MFT_WINDOW;
    if (lead > before) lead = before;
    int64_t start = off - lead;
    int64_t forward = MFT_WINDOW - lead;
    if (forward > remaining) forward = remaining;
    if (forward > s->bytes - off) forward = s->bytes - off;
    size_t length = (size_t)(lead + forward) / s->unit * s->unit;
    size_t head = off % s->unit;
    size_t needed = (head + n + s->unit - 1) / s->unit * s->unit;
    if (start % s->unit || (size_t)lead + n > length || length <= needed)
        return transfer(s, 0, buf, n, off);

    unsigned char page[MFT_WINDOW];
    if (cached_read(s, page, needed, off - (int64_t)head)) {
        memcpy(buf, page + head, n);
        return (ssize_t)n;
    }
    int retry_exact = 0;
    s->stats.reads++;
    errno = 0;
    ssize_t rc = s->ops.prefetch(s->ctx, page, length, start, &retry_exact);
    if (rc > 0) s->stats.read_bytes += (uint64_t)rc;
    if (rc != (ssize_t)length) {
        if (rc == -1 && retry_exact) {
            /* Re-read the demanded sectors through the normal error path.
             * Keep speculative reads off for the rest of this mount. */
            s->mft_prefetch_disabled = 1;
            return transfer(s, 0, buf, n, off);
        }
        return fail(s, rc < 0 ? errno : EIO);
    }
    cache_store(s, page, length, start);
    memcpy(buf, page + lead, n);
    return (ssize_t)n;
}

ssize_t sector_read_mft(sector *s, void *buf, size_t n, int64_t off,
                        int64_t before, int64_t remaining)
{
    pthread_mutex_lock(&s->lock);
    ssize_t rc = read_mft(s, buf, n, off, before, remaining);
    pthread_mutex_unlock(&s->lock);
    return rc;
}

ssize_t sector_write(sector *s, const void *buf, size_t n, int64_t off)
{
    pthread_mutex_lock(&s->lock);
    ssize_t rc = transfer(s, 1, (unsigned char *)buf, n, off);
    pthread_mutex_unlock(&s->lock);
    return rc;
}

int sector_sync(sector *s)
{
    int rc = 0;
    pthread_mutex_lock(&s->lock);
    if (s->stats.error) rc = fail(s, s->stats.error);
    else {
        s->stats.syncs++;
        errno = 0;
        if (s->ops.sync(s->ctx)) rc = fail(s, errno);
    }
    pthread_mutex_unlock(&s->lock);
    return rc;
}

int sector_abort(sector *s, int err)
{
    pthread_mutex_lock(&s->lock);
    int rc = fail(s, err);
    pthread_mutex_unlock(&s->lock);
    return rc;
}

sector_stats sector_get_stats(sector *s)
{
    pthread_mutex_lock(&s->lock);
    sector_stats stats = s->stats;
    for (unsigned i = 0; i < s->slots; ++i)
        stats.valid += s->tag[i] >= 0;
    pthread_mutex_unlock(&s->lock);
    return stats;
}

int sector_close(sector *s)
{
    int err = s->stats.error;
    pthread_mutex_destroy(&s->lock);
    free(s);
    if (!err) return 0;
    errno = err;
    return -1;
}
