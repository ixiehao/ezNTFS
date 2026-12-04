/* Private Darwin experiment. GPL-2.0-or-later. */
#include "session.h"
#include <CoreFoundation/CFRunLoop.h>
#include <IOKit/IOMessage.h>
#include <pthread.h>

typedef struct {
    ez_session_latch *session;
    IONotificationPortRef port;
    io_object_t interest;
    CFRunLoopSourceRef io_source, stop_source;
    CFRunLoopRef loop;
    pthread_t thread;
    pthread_mutex_t startup_lock;
    pthread_cond_t startup_complete;
    int stop_seen;
} raw_watch;

static void media_message(void *context, io_service_t media, natural_t message, void *argument)
{
    (void)media;
    (void)argument;
    if (message == kIOMessageServiceIsTerminated)
        ez_session_mark(context, ENODEV);
}

static void media_stop_source(void *context)
{
    raw_watch *watch = context;
    watch->stop_seen = 1;
    CFRunLoopStop(CFRunLoopGetCurrent());
}

static void *media_watch_loop(void *context)
{
    raw_watch *watch = context;
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    CFRunLoopAddSource(loop, watch->io_source, kCFRunLoopDefaultMode);
    CFRunLoopAddSource(loop, watch->stop_source, kCFRunLoopDefaultMode);
    pthread_mutex_lock(&watch->startup_lock);
    CFRetain(loop);
    watch->loop = loop;
    pthread_cond_signal(&watch->startup_complete);
    pthread_mutex_unlock(&watch->startup_lock);

    CFRunLoopRun();
    CFRunLoopRemoveSource(loop, watch->stop_source, kCFRunLoopDefaultMode);
    if (!watch->stop_seen)
        ez_session_mark(watch->session, EIO);

    /* Handle previously queued IOKit callbacks before detaching. A continuously
     * busy notification port leaves the session outcome indeterminate. */
    for (unsigned remaining = 64; remaining; --remaining) {
        if (CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0, true) != kCFRunLoopRunHandledSource)
            break;
        if (remaining == 1)
            ez_session_mark(watch->session, EIO);
    }
    CFRunLoopRemoveSource(loop, watch->io_source, kCFRunLoopDefaultMode);
    return NULL;
}

static void media_watch_stop(raw_watch *watch)
{
    if (watch->loop) {
        CFRunLoopSourceSignal(watch->stop_source);
        CFRunLoopWakeUp(watch->loop);
        /* This is always the owner foreground thread, joining its own
         * joinable worker after the last I/O. Never release a live refcon. */
        if (pthread_join(watch->thread, NULL))
            abort();
        CFRelease(watch->loop);
    }
    if (watch->interest)
        IOObjectRelease(watch->interest);
    if (watch->port)
        IONotificationPortDestroy(watch->port);
    if (watch->stop_source)
        CFRelease(watch->stop_source);
}

/* The caller retains the exact identity-checked IOMedia for the watch's
 * lifetime. IOKit binds the callback to that service and this latch. */
static int media_watch_start(raw_watch *watch, io_service_t media, ez_session_latch *session)
{
    watch->session = session;
    CFRunLoopSourceContext control = {
        .info = watch,
        .perform = media_stop_source,
    };
    watch->port = IONotificationPortCreate(kIOMainPortDefault);
    if (!watch->port)
        return ENOMEM;
    watch->io_source = IONotificationPortGetRunLoopSource(watch->port);
    watch->stop_source = CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &control);
    if (!watch->io_source || !watch->stop_source)
        return ENOMEM;
    if (IOServiceAddInterestNotification(watch->port, media, kIOGeneralInterest,
                                         media_message, session, &watch->interest) != KERN_SUCCESS)
        return EIO;

    int error = pthread_mutex_init(&watch->startup_lock, NULL);
    if (error)
        return error;
    error = pthread_cond_init(&watch->startup_complete, NULL);
    if (!error) {
        error = pthread_create(&watch->thread, NULL, media_watch_loop, watch);
        if (!error) {
            pthread_mutex_lock(&watch->startup_lock);
            while (!watch->loop)
                pthread_cond_wait(&watch->startup_complete, &watch->startup_lock);
            pthread_mutex_unlock(&watch->startup_lock);
        }
        pthread_cond_destroy(&watch->startup_complete);
    }
    pthread_mutex_destroy(&watch->startup_lock);
    return error;
}
