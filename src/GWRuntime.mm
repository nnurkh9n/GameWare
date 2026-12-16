#include "GWRuntime.hpp"
#include "GWTarget.hpp"

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <os/log.h>
#include <mach-o/dyld.h>
#include <atomic>
#include <cstdarg>
#include <cstdio>
#include <cstring>
#include <mutex>
#include <unordered_map>

namespace gw {

static uintptr_t gBase = 0;
static bool      gBaseResolved = false;

uintptr_t Base() {
    if (gBaseResolved) return gBase;
    gBaseResolved = true;
    for (uint32_t i = 0; i < _dyld_image_count(); ++i) {
        const char* name = _dyld_get_image_name(i);
        if (!name) continue;
        if (strstr(name, T::kImage) && strstr(name, ".framework")) {
            gBase = reinterpret_cast<uintptr_t>(_dyld_get_image_header(i));
            break;
        }
    }
    return gBase;
}

bool IdentityMatches() {
    NSBundle* b = [NSBundle mainBundle];
    NSString* bundleId = [b bundleIdentifier];
    NSString* version  = [b objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    NSString* build    = [b objectForInfoDictionaryKey:@"CFBundleVersion"];
    NSArray<NSString*>* parts = bundleId ? [bundleId componentsSeparatedByString:@"."] : nil;
    NSString* wantVersion = [NSString stringWithUTF8String:T::kVersion];
    NSString* wantBuild   = [NSString stringWithUTF8String:T::kBuildNumber];
    BOOL ok = parts && [parts containsObject:@"CounterFlame"] &&
              version && [version isEqualToString:wantVersion] &&
              build && [build isEqualToString:wantBuild];
    Log("[identity] %s %s (%s) matches=%d base=%p",
        bundleId.UTF8String ?: "?", version.UTF8String ?: "?",
        build.UTF8String ?: "?", (int)ok, (void*)Base());
    return ok;
}

void Log(const char* fmt, ...) {
    char buf[768];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    os_log(OS_LOG_DEFAULT, "[GW] %{public}s", buf);
}

void LogOnce(int key, const char* fmt, ...) {
    static std::mutex m;
    static std::unordered_map<int, char> seen;
    std::lock_guard<std::mutex> lock(m);
    if (seen.count(key)) return;
    seen[key] = 1;
    char buf[768];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    os_log(OS_LOG_DEFAULT, "[GW] %{public}s", buf);
}

namespace {

// A screenshot is a single frame, so the reveal has to outlive the capture
// itself: shove the overlay out of the way, then restore it.
std::atomic<double> gScreenshotLatch{0.0};
std::atomic<bool>   gCaptureObserversInstalled{false};

void LatchScreenshot() {
    gScreenshotLatch.store(CFAbsoluteTimeGetCurrent() + 0.75);
    Log("[streamer] screenshot detected, overlay concealed for 750ms");
}

void InstallCaptureObservers() {
    bool expected = false;
    if (!gCaptureObserversInstalled.compare_exchange_strong(expected, true)) return;
    NSNotificationCenter* center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIApplicationUserDidTakeScreenshotNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification* note) { LatchScreenshot(); }];
    [center addObserverForName:UIScreenCapturedDidChangeNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification* note) {
                        Log("[streamer] capture state changed: captured=%d",
                            (int)UIScreen.mainScreen.isCaptured);
                    }];
}

} // namespace

bool ScreenCaptured() {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ InstallCaptureObservers(); });
    double until = gScreenshotLatch.load();
    if (until > 0.0 && CFAbsoluteTimeGetCurrent() < until) return true;
    UIScreen* main = UIScreen.mainScreen;
    if (!main) return false;
    if (@available(iOS 11.0, *)) {
        if (main.isCaptured) return true;
    }
    for (UIScreen* screen in UIScreen.screens)
        if (screen != main && screen.mirroredScreen == main) return true;
    return false;
}

} // namespace gw
