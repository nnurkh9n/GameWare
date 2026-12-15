#include "GWRuntime.hpp"
#include "GWTarget.hpp"

#import <Foundation/Foundation.h>
#import <os/log.h>
#include <mach-o/dyld.h>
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

} // namespace gw
