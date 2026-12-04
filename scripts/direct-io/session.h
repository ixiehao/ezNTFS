/* SPDX-License-Identifier: GPL-2.0-or-later */
#ifndef EZNTFS_RECOVERY_SESSION_H
#define EZNTFS_RECOVERY_SESSION_H

#include <errno.h>
#include <stdatomic.h>

/* One terminal latch per device opening. The observer may never take an I/O lock. */
_Static_assert(ATOMIC_INT_LOCK_FREE == 2, "the observer requires lock-free atomics");

typedef struct {
    atomic_int error;
} ez_session_latch;

static inline void ez_session_init(ez_session_latch *session)
{
    atomic_init(&session->error, 0);
}

static inline int ez_session_mark(ez_session_latch *session, int error)
{
    int previous = 0;
    error = error > 0 ? error : EIO;
    if (atomic_compare_exchange_strong(&session->error, &previous, error))
        return error;
    return previous;
}

static inline int ez_session_get(const ez_session_latch *session)
{
    return atomic_load(&session->error);
}

/* This read-modify-write orders a single success against invalidation. It is
 * distinct from an entry check, and cannot retract an already committed reply. */
static inline int ez_session_commit(ez_session_latch *session)
{
    int previous = 0;
    atomic_compare_exchange_strong(&session->error, &previous, 0);
    return previous;
}

#endif
