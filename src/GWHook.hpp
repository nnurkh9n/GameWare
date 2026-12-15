// GWHook.hpp - minimal arm64 inline patch primitive.
//
// Redirect: overwrite 16 bytes at the target with
//     ldr x16, #8 ; br x16 ; .quad hookFn
// The original 16 bytes are saved; CallThrough restores them for the duration
// of the call and re-applies the veneer afterwards, so no relocation is needed.
// Only for methods called from the Unity main thread.

#pragma once

#include <cstdint>
#include <cstring>
#include <utility>
#include <libkern/OSCacheControl.h>

namespace gw {

struct Patch {
    uintptr_t addr = 0;
    uint8_t   saved[16] = {0};
    uint32_t  savedLen = 0;
    bool      installed = false;
};

bool MakeWritable(void* addr, size_t len);
bool InstallRedirect(Patch& p, uintptr_t targetAddr, void* hookFn);
void RemovePatch(Patch& p);

template <class F, class... A>
inline auto CallThrough(Patch& p, A... args) -> decltype(std::declval<F>()(args...)) {
    uint8_t veneer[16];
    if (!p.installed) {
        return reinterpret_cast<F>(p.addr)(args...);
    }
    memcpy(veneer, reinterpret_cast<void*>(p.addr), p.savedLen);
    memcpy(reinterpret_cast<void*>(p.addr), p.saved, p.savedLen);
    sys_icache_invalidate(reinterpret_cast<void*>(p.addr), p.savedLen);

    auto r = reinterpret_cast<F>(p.addr)(args...);

    memcpy(reinterpret_cast<void*>(p.addr), veneer, p.savedLen);
    sys_icache_invalidate(reinterpret_cast<void*>(p.addr), p.savedLen);
    return r;
}

template <class F, class... A>
inline void CallThroughVoid(Patch& p, A... args) {
    uint8_t veneer[16];
    if (!p.installed) {
        reinterpret_cast<F>(p.addr)(args...);
        return;
    }
    memcpy(veneer, reinterpret_cast<void*>(p.addr), p.savedLen);
    memcpy(reinterpret_cast<void*>(p.addr), p.saved, p.savedLen);
    sys_icache_invalidate(reinterpret_cast<void*>(p.addr), p.savedLen);

    reinterpret_cast<F>(p.addr)(args...);

    memcpy(reinterpret_cast<void*>(p.addr), veneer, p.savedLen);
    sys_icache_invalidate(reinterpret_cast<void*>(p.addr), p.savedLen);
}

} // namespace gw
