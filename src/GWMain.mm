// GWMain.mm - identity-gated core with a settings-only UIKit panel.
//
// Startup order:
//   1. constructor logs "[init] loaded"
//   2. on the main queue, 2 s later: check image + app identity
//   3. load local settings and request the UIKit panel
// No lifecycle redirects or gameplay writes are installed in this slice.

#import <Foundation/Foundation.h>

#include <cstdlib>

#include "GWRuntime.hpp"
#include "GWConfig.hpp"
#include "GWMenu.hpp"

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

    LoadConfig();
    PresentMenu();
    Log("[init] core ready: hooks=disabled menu=settings-only");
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
