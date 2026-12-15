// GWMain.mm - entry for the minimal core slice.
//
// Slice 1 scope: identity gate + lifecycle discovery only.
// No panel, no feature hooks, no persisted state, no feature writes.
//
// Startup order:
//   1. constructor logs "[init] loaded"
//   2. on the main queue, 2 s later: check image + app identity
//   3. install the six lifecycle redirects and log the count
//   4. each redirect logs the first instance it sees (LogOnce keys 21..24)

#import <Foundation/Foundation.h>

#include <cstdlib>

#include "GWRegistry.hpp"
#include "GWRuntime.hpp"

using namespace gw;

static void Bootstrap() {
    if (getenv("GW_DISABLE")) {
        Log("[init] GW_DISABLE set, abort");
        return;
    }
    if (!Base()) {
        Log("[init] UnityFramework image not present, abort");
        return;
    }
    if (!IdentityMatches()) {
        Log("[init] identity mismatch, abort");
        return;
    }

    int redirects = InstallRegistryHooks();
    Log("[init] core ready: redirects=%d/6", redirects);
}

__attribute__((constructor))
static void GWEntry() {
    @autoreleasepool {
        Log("[init] loaded");
        // At constructor time Unity has not initialised yet; bootstrap on the
        // main queue after the engine image and bundle are ready.
        dispatch_async(dispatch_get_main_queue(), ^{
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                @try {
                    Bootstrap();
                } @catch (NSException* e) {
                    Log("[init] exception: %s", e.reason.UTF8String ?: "?");
                }
            });
        });
    }
}
