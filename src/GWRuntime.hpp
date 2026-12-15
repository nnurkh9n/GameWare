// GWRuntime.hpp - image base, identity gate, logging, null check.
//
// UnityFramework exports no il2cpp_* symbols, so nothing is resolved through
// the IL2CPP API; addresses come from GWTarget.hpp and are validated against
// the image base and the app identity at run time.

#pragma once

#include <cstdint>

namespace gw {

// Slide base of UnityFramework, or 0 if the image is not loaded.
uintptr_t Base();

// Bundle id components contain "CounterFlame" and the marketing version matches.
bool IdentityMatches();

void Log(const char* fmt, ...) __attribute__((format(printf, 1, 2)));
void LogOnce(int key, const char* fmt, ...) __attribute__((format(printf, 2, 3)));

// UnityEngine.Object keeps its native pointer at +0x10; null means destroyed.
inline bool Alive(void* obj) {
    return obj && *reinterpret_cast<void**>(reinterpret_cast<char*>(obj) + 0x10) != nullptr;
}

} // namespace gw
