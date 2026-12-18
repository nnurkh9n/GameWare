// GWMain.mm - identity-gated core with a UIKit panel and feature engine.
//
// Startup order:
//   1. constructor logs "[init] loaded"
//   2. on the main queue, 2 s later: check image + app identity
//   3. load local settings, start the IL2CPP feature engine, show the panel
// No lifecycle redirects or raw code patches are installed.

#import <Foundation/Foundation.h>

#include <cstdlib>

#include "GWRuntime.hpp"
#include "GWConfig.hpp"
#include "GWMenu.hpp"
#include "GWFeatures.hpp"

using namespace gw;

static void ResetOnceForBuild() {
    NSUserDefaults* d = [NSUserDefaults standardUserDefaults];
    if (![[d stringForKey:@"gw.boot.tag"] isEqualToString:@"diag3"]) {
        [d removeObjectForKey:@"gw.state"];
        [d setObject:@"diag3" forKey:@"gw.boot.tag"];
        [d synchronize];
    }
}

static void Bootstrap() {
    CrashStage("bootstrap");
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

    ResetOnceForBuild();
    LoadConfig();
    CrashStage("bootstrap:menu");
    PresentMenu();
    CrashStage("bootstrap:ready");
    Log("[init] menu ready, engine init deferred");

    // The reflection engine touches IL2CPP; start it only once the game has
    // finished loading its first scene, so a startup crash cannot come from
    // the bridge or the tick.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @try {
            CrashStage("engine:init");
            bool features = Features::Init();
            if (features) {
                CrashStage("engine:start");
                Features::Start();
            }
            CrashStage("bootstrap:ready");
            Log("[init] core ready: features=%d menu=runtime", (int)features);
        } @catch (NSException* e) {
            Log("[init] engine exception: %s", e.reason.UTF8String ?: "?");
        }
    });
}

__attribute__((constructor))
static void GWEntry() {
    @autoreleasepool {
        InstallCrashRecorder();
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
