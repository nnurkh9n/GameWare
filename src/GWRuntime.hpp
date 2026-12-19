// GWRuntime.hpp - image base, identity gate, logging, null check.
//
// Gameplay types are resolved at run time through the il2cpp_* exports of
// UnityFramework (see GWIl2Cpp.mm). The image base and app identity are still
// validated here before the feature engine is allowed to start.

#pragma once

#include <cstddef>
#include <cstdint>
#include <setjmp.h>
#include <signal.h>

namespace gw {

// Slide base of UnityFramework, or 0 if the image is not loaded.
uintptr_t Base();

// Bundle id components contain "CounterFlame" and the marketing version matches.
bool IdentityMatches();

void Log(const char* fmt, ...) __attribute__((format(printf, 1, 2)));
void LogOnce(int key, const char* fmt, ...) __attribute__((format(printf, 2, 3)));

// True while the main screen is being recorded, streamed or mirrored, and for a
// short window after a manual screenshot. Polled (no layout or orientation
// changes), installed lazily the first time it is asked.
bool ScreenCaptured();

// On-device diagnostics: breadcrumbs go to Documents/gw.log and the stage the
// process died in is written to Documents/gw.crash by a fatal-signal handler.
void CrashStage(const char* stage);
void InstallCrashRecorder();
bool CopyLastCrash(char* out, size_t cap);

// Recoverable fault guard: while armed, a SIGSEGV/SIGBUS inside the guarded
// block longjmps back to the sigsetjmp site instead of terminating the app.
extern sigjmp_buf gFaultJmp;
extern volatile sig_atomic_t gFaultArmed;

// UnityEngine.Object keeps its native pointer at +0x10; null means destroyed.
inline bool Alive(void* obj) {
    return obj && *reinterpret_cast<void**>(reinterpret_cast<char*>(obj) + 0x10) != nullptr;
}

} // namespace gw
