#include "GWRegistry.hpp"
#include "GWRuntime.hpp"
#include "GWHook.hpp"
#include "GWTarget.hpp"

#include <algorithm>

namespace gw {

Registry& Reg() {
    static Registry r;
    return r;
}

// ---- Table --------------------------------------------------------------

void Table::Add(void* obj) {
    if (!Alive(obj)) return;
    if (Contains(obj)) return;
    if (items_.size() >= cap_) items_.erase(items_.begin());
    items_.push_back(Entry{obj, *reinterpret_cast<void**>(obj)});
}

void Table::Remove(void* obj) {
    items_.erase(std::remove_if(items_.begin(), items_.end(),
                                [obj](const Entry& e) { return e.obj == obj; }),
                 items_.end());
}

bool Table::Contains(void* obj) const {
    for (const auto& e : items_)
        if (e.obj == obj) return true;
    return false;
}

size_t Table::Prune() {
    items_.erase(std::remove_if(items_.begin(), items_.end(),
                                [](const Entry& e) {
                                    if (!Alive(e.obj)) return true;
                                    // class pointer change == reused allocation
                                    return *reinterpret_cast<void**>(e.obj) != e.klass;
                                }),
                 items_.end());
    return items_.size();
}

void Registry::PruneAll() {
    controllers.Prune();
    aimings.Prune();
    cullings.Prune();
    hulls.Prune();
}

// ---- lifecycle redirects ------------------------------------------------

static Patch pPCAwake, pAimStart, pCullOn, pCullOff, pHullOn, pHullOff;

// IL2CPP instance methods take (this, const MethodInfo*). Keep the incoming
// methodInfo and forward it: never call the original with a clobbered x1.
static void hook_PCAwake(void* self, const void* methodInfo) {
    Reg().controllers.Add(self);
    LogOnce(21, "[reg] PlayerController registered %p", self);
    CallThroughVoid<void (*)(void*, const void*)>(pPCAwake, self, methodInfo);
}

static void hook_AimStart(void* self, const void* methodInfo) {
    Reg().aimings.Add(self);
    LogOnce(22, "[reg] PlayerAiming registered %p", self);
    CallThroughVoid<void (*)(void*, const void*)>(pAimStart, self, methodInfo);
}

static void hook_CullOn(void* self, const void* methodInfo) {
    Reg().cullings.Add(self);
    LogOnce(23, "[reg] PlayerCulling enabled %p", self);
    CallThroughVoid<void (*)(void*, const void*)>(pCullOn, self, methodInfo);
}

static void hook_CullOff(void* self, const void* methodInfo) {
    Reg().cullings.Remove(self);
    CallThroughVoid<void (*)(void*, const void*)>(pCullOff, self, methodInfo);
}

static void hook_HullOn(void* self, const void* methodInfo) {
    Reg().hulls.Add(self);
    LogOnce(24, "[reg] PlayerHull enabled %p", self);
    CallThroughVoid<void (*)(void*, const void*)>(pHullOn, self, methodInfo);
}

static void hook_HullOff(void* self, const void* methodInfo) {
    Reg().hulls.Remove(self);
    CallThroughVoid<void (*)(void*, const void*)>(pHullOff, self, methodInfo);
}

int InstallRegistryHooks() {
    if (!Base()) {
        Log("[reg] UnityFramework not loaded");
        return 0;
    }
    int n = 0;
    n += InstallRedirect(pPCAwake, Base() + T::PlayerController_Awake,
                         reinterpret_cast<void*>(&hook_PCAwake));
    n += InstallRedirect(pAimStart, Base() + T::PlayerAiming_Start,
                         reinterpret_cast<void*>(&hook_AimStart));
    n += InstallRedirect(pCullOn, Base() + T::PlayerCulling_OnEnable,
                         reinterpret_cast<void*>(&hook_CullOn));
    n += InstallRedirect(pCullOff, Base() + T::PlayerCulling_OnDisable,
                         reinterpret_cast<void*>(&hook_CullOff));
    n += InstallRedirect(pHullOn, Base() + T::PlayerHull_OnEnable,
                         reinterpret_cast<void*>(&hook_HullOn));
    n += InstallRedirect(pHullOff, Base() + T::PlayerHull_OnDisable,
                         reinterpret_cast<void*>(&hook_HullOff));
    Log("[reg] lifecycle redirects installed: %d/6", n);
    return n;
}

} // namespace gw
