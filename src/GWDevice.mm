// GWDevice.mm - hardware identifier rotation.
//
// Two layers:
//   1. -[UIDevice identifierForVendor] and -[ASIdentifierManager
//      advertisingIdentifier] are swizzled to return a stored fake UUID. Unity
//      derives SystemInfo.deviceUniqueIdentifier from the vendor identifier on
//      iOS, so both the engine API and the game's own auth object pick up the
//      fake without touching managed memory.
//   2. Any NSUserDefaults key that looks like a cached install identity is
//      removed on install, because the game keeps its own copy next to the
//      engine one and would otherwise keep reporting the old value.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

#include "GWDevice.hpp"

#include <stdio.h>

namespace {

NSString* const kStoredKey = @"gw.device.ident";
bool gSpoof = false;
bool gInstalled = false;
char gCachedId[64] = {0};

// Random per-install identity. Persisted so every launch inside one install
// reports the same value - the account must not look like a new device on each
// relaunch - while a reinstall produces a fresh one, which is the point of the
// rotation.
NSString* CanonicalUuid(NSString* v) {
    if (v.length == 32) {
        return [NSString stringWithFormat:@"%@-%@-%@-%@-%@",
                [v substringWithRange:NSMakeRange(0, 8)],
                [v substringWithRange:NSMakeRange(8, 4)],
                [v substringWithRange:NSMakeRange(12, 4)],
                [v substringWithRange:NSMakeRange(16, 4)],
                [v substringWithRange:NSMakeRange(20, 12)]];
    }
    return v;
}

NSString* FakeIdentity() {
    NSUserDefaults* d = [NSUserDefaults standardUserDefaults];
    NSString* v = [d stringForKey:kStoredKey];
    if (v.length < 16) {
        // Standard dashed UUID form: -[NSUUID initWithUUIDString:] rejects the
        // dashless hex form and returns nil, which is what crashed a build
        // that handed that nil straight back to Unity.
        v = [[NSUUID UUID] UUIDString];
        [d setObject:v forKey:kStoredKey];
        [d synchronize];
    } else if (v.length == 32) {
        v = CanonicalUuid(v);
        [d setObject:v forKey:kStoredKey];
        [d synchronize];
    }
    return v;
}

void CacheIdentity() {
    NSString* v = FakeIdentity();
    NSString* flat = [v stringByReplacingOccurrencesOfString:@"-" withString:@""];
    const char* utf8 = flat.UTF8String ?: "";
    snprintf(gCachedId, sizeof(gCachedId), "%s", utf8);
}

// Drops cached identity keys the game wrote itself. Only keys whose name looks
// like a device fingerprint are touched; audio, video and input settings keep
// their names and survive.
void ScrubDefaults() {
    NSUserDefaults* d = [NSUserDefaults standardUserDefaults];
    NSDictionary* all = [d dictionaryRepresentation];
    NSArray<NSString*>* needles = @[ @"deviceid", @"device_id", @"deviceuid",
                                     @"uuid", @"idfa", @"hwid", @"installid",
                                     @"machineid", @"serial", @"vendorid" ];
    for (NSString* key in all) {
        if (![key isKindOfClass:[NSString class]]) continue;
        NSString* low = [key lowercaseString];
        for (NSString* needle in needles) {
            if ([low containsString:needle]) {
                [d removeObjectForKey:key];
                break;
            }
        }
    }
    [d synchronize];
}

IMP gOrigVendor = nullptr;
IMP gOrigAd = nullptr;

id HookVendor(id self, SEL _cmd) {
    if (gSpoof) {
        NSUUID* u = [[NSUUID alloc] initWithUUIDString:FakeIdentity()];
        if (u) return u;
    }
    return gOrigVendor ? ((id (*)(id, SEL))gOrigVendor)(self, _cmd) : nil;
}

id HookAdvertising(id self, SEL _cmd) {
    if (gSpoof) {
        NSUUID* u = [[NSUUID alloc] initWithUUIDString:FakeIdentity()];
        if (u) return u;
    }
    return gOrigAd ? ((id (*)(id, SEL))gOrigAd)(self, _cmd) : nil;
}

void Swap(Class cls, SEL sel, IMP replacement, IMP* store) {
    if (!cls || !sel) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    if (store) *store = method_getImplementation(m);
    method_setImplementation(m, replacement);
}

} // namespace

namespace gw {
namespace device {

void InstallHooks() {
    CacheIdentity();
    ScrubDefaults();

    Swap([UIDevice class], @selector(identifierForVendor), (IMP)HookVendor, &gOrigVendor);

    // The advertising identifier only exists when AdSupport is loaded; swizzle
    // it lazily so a build without the framework does not crash.
    Class adCls = objc_getClass("ASIdentifierManager");
    if (adCls) {
        Swap(adCls, @selector(advertisingIdentifier), (IMP)HookAdvertising, &gOrigAd);
    }
}

void Install() {
    // Swizzling is deferred until the spoof is actually switched on: with the
    // default config no UIDevice selector is touched at startup at all.
    if (!gSpoof || gInstalled) return;
    gInstalled = true;
    InstallHooks();
}

void SetSpoof(bool on) {
    if (on && !gInstalled) {
        gInstalled = true;
        InstallHooks();
    }
    gSpoof = on;
}
bool SpoofActive() { return gSpoof; }
const char* CurrentId() { return gCachedId; }

void Rotate() {
    NSUserDefaults* d = [NSUserDefaults standardUserDefaults];
    [d removeObjectForKey:kStoredKey];
    [d synchronize];
    ScrubDefaults();
    CacheIdentity();
}

} // namespace device
} // namespace gw
