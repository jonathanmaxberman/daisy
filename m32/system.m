/* System frameworks for rewritten 32-bit Mac programs that the other files do not cover: DiskArbitration and
   Launch Services.
   DA objects are CF objects, so the program holds handles; a callback the program registers is called through a
   native one that carries the program's function and context. */
#import <Foundation/Foundation.h>
#include <DiskArbitration/DiskArbitration.h>
#include <CoreServices/CoreServices.h>
#include <pthread.h>
#include "m32.h"

#define O(h) ((id)m32_o(h))
#define H(o) m32_h((void *)(o))
#define CF(h) ((CFTypeRef)m32_o(h))

/* ---- DiskArbitration: approval sessions and the unmount approval callback (a program that keeps a disk's files
   open says no to its unmounting) */
typedef struct dacb { uint32_t fn, ctx; struct dacb *next; } dacb;
static dacb *g_dacbs; static pthread_mutex_t g_dalk = PTHREAD_MUTEX_INITIALIZER;
static dacb *dacb_for(uint32_t fn, uint32_t ctx, int make) {
    pthread_mutex_lock(&g_dalk);
    dacb *c = g_dacbs;
    while (c && !(c->fn == fn && c->ctx == ctx)) c = c->next;
    if (!c && make) { c = calloc(1, sizeof *c); c->fn = fn; c->ctx = ctx; c->next = g_dacbs; g_dacbs = c; }
    pthread_mutex_unlock(&g_dalk);
    return c;
}
static DADissenterRef unmount_approval(DADiskRef disk, void *context) {   /* DADiskUnmountApprovalCallback */
    dacb *c = context; uint32_t w[2] = {H(disk), c->ctx};
    uint32_t r = (uint32_t)m32_call(c->fn, w, 2);
    DADissenterRef d = r ? (DADissenterRef)CF(r) : NULL;
    if (d) CFRetain(d);       /* DiskArbitration releases what the callback returns; the handle keeps its own */
    return d;
}
MAC(DAApprovalSessionCreate) { return H(DAApprovalSessionCreate(NULL)); }
MAC(DAApprovalSessionScheduleWithRunLoop)   { DAApprovalSessionScheduleWithRunLoop((DAApprovalSessionRef)CF(a[0]), (CFRunLoopRef)CF(a[1]), CF(a[2])); return 0; }
MAC(DAApprovalSessionUnscheduleFromRunLoop) { DAApprovalSessionUnscheduleFromRunLoop((DAApprovalSessionRef)CF(a[0]), (CFRunLoopRef)CF(a[1]), CF(a[2])); return 0; }
MAC(DARegisterDiskUnmountApprovalCallback) {   /* (session, match dictionary, callback, context) */
    DARegisterDiskUnmountApprovalCallback((DAApprovalSessionRef)CF(a[0]), a[1] ? CF(a[1]) : NULL, unmount_approval, dacb_for(a[2], a[3], 1));
    return 0;
}
MAC(DAUnregisterApprovalCallback) {            /* (session, callback, context) */
    dacb *c = dacb_for(a[1], a[2], 0);
    if (c) DAUnregisterApprovalCallback((DAApprovalSessionRef)CF(a[0]), (void *)unmount_approval, c);
    return 0;
}
MAC(DADiskCopyDescription) { return H(DADiskCopyDescription((DADiskRef)CF(a[0]))); }
MAC(DADissenterCreate)     { return H(DADissenterCreate(NULL, (DAReturn)a[1], a[2] ? CF(a[2]) : NULL)); }

/* ---- Launch Services. An FSRef (80 bytes) has the same layout in both views; LSItemInfoRecord is
   {flags, filetype, creator, CFStringRef extension}: 16 bytes here, the extension a handle. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
MAC(LSFindApplicationForInfo) {   /* (creator, bundleID, name, FSRef *outApp, CFURLRef *outAppURL) */
    CFURLRef u = NULL;
    OSStatus e = LSFindApplicationForInfo(a[0], a[1] ? CF(a[1]) : NULL, a[2] ? CF(a[2]) : NULL, a[3] ? P(a[3]) : NULL, a[4] ? &u : NULL);
    if (a[4]) *(uint32_t *)P(a[4]) = u ? H(u) : 0;
    return (uint32_t)e;
}
MAC(LSCopyApplicationURLsForURL) { return H(LSCopyApplicationURLsForURL(CF(a[0]), a[1])); }
MAC(LSCopyKindStringForURL) { CFStringRef k = NULL; OSStatus e = LSCopyKindStringForURL(CF(a[0]), &k); *(uint32_t *)P(a[1]) = k ? H(k) : 0; return (uint32_t)e; }
MAC(LSCopyItemAttribute) {        /* (const FSRef *, LSRolesMask, CFStringRef attribute, CFTypeRef *value) */
    CFTypeRef v = NULL; OSStatus e = LSCopyItemAttribute(P(a[0]), a[1], CF(a[2]), &v);
    *(uint32_t *)P(a[3]) = v ? H(v) : 0; return (uint32_t)e;
}
MAC(LSCopyItemInfoForURL) {       /* (CFURLRef, LSRequestedInfo, LSItemInfoRecord *) */
    LSItemInfoRecord r = {0}; OSStatus e = LSCopyItemInfoForURL(CF(a[0]), a[1], &r);
    uint32_t *o = P(a[2]); o[0] = r.flags; o[1] = r.filetype; o[2] = r.creator; o[3] = r.extension ? H(r.extension) : 0;
    return (uint32_t)e;
}
#pragma clang diagnostic pop
