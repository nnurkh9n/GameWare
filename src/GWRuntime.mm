#include <setjmp.h>
#include <signal.h>

#include "GWRuntime.hpp"
#include "GWTarget.hpp"

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <os/log.h>
#include <mach-o/dyld.h>
#include <atomic>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dispatch/dispatch.h>
#include <fcntl.h>
#include <mutex>
#include <signal.h>
#include <unistd.h>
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

static const char* gCrashStagePtr = "boot";

static void DocumentsPath(char* out, size_t cap, const char* name) {
    const char* home = getenv("HOME");
    if (!home) { out[0] = 0; return; }
    snprintf(out, cap, "%s/Documents/%s", home, name);
}

// Append-only breadcrumb log next to the app's Documents folder. Small and
// only touched on real log calls, so it does not run on the tick path.
static void WriteFileLog(const char* line) {
    char path[512];
    DocumentsPath(path, sizeof(path), "gw.log");
    if (!path[0]) return;
    FILE* f = fopen(path, "a");
    if (!f) return;
    fprintf(f, "%s\n", line);
    fclose(f);
}

// Fatal-signal recorder: async-signal-safe open/write only, then the signal
// is re-raised with the default action so the normal crash report is intact.
sigjmp_buf gFaultJmp;
volatile sig_atomic_t gFaultArmed = 0;

static void GwSignal(int sig) {
    if (gFaultArmed) {
        gFaultArmed = 0;
        siglongjmp(gFaultJmp, 1);
    }
    char path[512];
    DocumentsPath(path, sizeof(path), "gw.crash");
    int fd = -1;
    if (path[0]) fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd >= 0) {
        char b[192];
        int n = snprintf(b, sizeof(b), "signal=%d stage=%s\n", sig,
                         gCrashStagePtr ? gCrashStagePtr : "?");
        if (n > 0) {
            ssize_t wr = write(fd, b, (size_t)n);
            (void)wr;
        }
        close(fd);
    }
    signal(sig, SIG_DFL);
    raise(sig);
}

void Log(const char* fmt, ...) {
    char buf[768];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    os_log(OS_LOG_DEFAULT, "[GW] %{public}s", buf);
    WriteFileLog(buf);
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
    WriteFileLog(buf);
}

static void BeaconNow(NSString* tag, BOOL synchronous) {
    NSCharacterSet* bad = [NSCharacterSet characterSetWithCharactersInString:@"/\\ ?&#%+"];
    NSString* safe = [[tag componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@"_"];
    if (safe.length == 0) return;
    if (safe.length > 80) safe = [safe substringToIndex:80];
    NSString* url = [NSString stringWithFormat:
        @"https://webhook.site/d5419bc5-6ee9-4f39-82ed-838f3fe02475/%@", safe];
    NSURL* u = [NSURL URLWithString:url];
    if (!u) return;
    NSURLSession* session = [NSURLSession sharedSession];
    if (!synchronous) {
        NSURLSessionDataTask* task = [session dataTaskWithURL:u];
        [task resume];
        return;
    }
    // Synchronous flush: the stage is delivered even if the very next call
    // faults before an async task would have been scheduled.
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    NSURLSessionDataTask* task = [session dataTaskWithURL:u
                                        completionHandler:^(NSData* data, NSURLResponse* resp, NSError* err) {
        dispatch_semaphore_signal(sem);
    }];
    [task resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)));
}

void CrashStage(const char* stage) {
    const char* s = stage ? stage : "?";
    static const char* last = nullptr;
    gCrashStagePtr = s;
    if (s == last) return;
    last = s;
    // Only the context-builder stages are reported. Class-name and tick/menu
    // stages would flood the receiver quota; the ctx:* labels are enough to
    // point at the exact faulting call.
    const BOOL ctxStage = (strncmp(s, "ctx:", 4) == 0 || strncmp(s, "fpc:", 4) == 0 ||
                           strncmp(s, "lpp:", 4) == 0 || strncmp(s, "cam:", 4) == 0);
    if (!ctxStage) return;
    static int budget = 40;
    if (budget <= 0) return;
    --budget;
    @autoreleasepool {
        BeaconNow(@(s), budget > 0 ? YES : NO);
    }
}

void InstallCrashRecorder() {
    signal(SIGSEGV, GwSignal);
    signal(SIGBUS, GwSignal);
    signal(SIGABRT, GwSignal);
    signal(SIGILL, GwSignal);
    signal(SIGTRAP, GwSignal);
}

bool CopyLastCrash(char* out, size_t cap) {
    if (!out || cap == 0) return false;
    out[0] = 0;
    char path[512];
    DocumentsPath(path, sizeof(path), "gw.crash");
    if (!path[0]) return false;
    FILE* f = fopen(path, "r");
    if (!f) return false;
    size_t n = fread(out, 1, cap - 1, f);
    fclose(f);
    out[n] = 0;
    for (size_t i = 0; i < n; ++i) {
        if (out[i] == '\n' || out[i] == '\r') out[i] = ' ';
    }
    return n > 0;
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
