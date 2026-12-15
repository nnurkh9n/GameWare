// GWRegistry.hpp - instance discovery without il2cpp exports.
//
// Lifecycle methods are redirected once; each hook records `this` (managed
// object pointer + its class pointer) and then runs the original code.
// Lists are pruned by liveness, and a class-pointer change marks a reused
// allocation (stale instance) so later slices never read a replaced object.

#pragma once

#include <cstdint>
#include <vector>

namespace gw {

struct Entry {
    void* obj = nullptr;
    void* klass = nullptr;
};

class Table {
public:
    explicit Table(size_t cap = 96) : cap_(cap) {}

    void Add(void* obj);
    void Remove(void* obj);
    size_t Prune();
    void* At(size_t i) const { return items_[i].obj; }
    size_t Size() const { return items_.size(); }
    const std::vector<Entry>& Items() const { return items_; }
    bool Contains(void* obj) const;

private:
    std::vector<Entry> items_;
    size_t cap_;
};

struct Registry {
    Table controllers;
    Table aimings;
    Table cullings;
    Table hulls;

    void PruneAll();
};

Registry& Reg();

// Installs every lifecycle redirect, returns how many were installed (0..6).
int InstallRegistryHooks();

} // namespace gw
