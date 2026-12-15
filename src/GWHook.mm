#include "GWHook.hpp"

#include <mach/mach.h>
#include <sys/mman.h>
#include <unistd.h>

namespace gw {

static constexpr uint32_t kLdrX16 = 0x58000050u;  // ldr x16, #8
static constexpr uint32_t kBrX16  = 0xD61F0200u;  // br  x16

// __TEXT is mapped r-x with maxprot r-x, so plain mprotect is refused. vm_protect
// with VM_PROT_COPY asks Mach for a private writable copy of the code pages.
bool MakeWritable(void* addr, size_t len) {
    if (!addr || len == 0) return false;

    vm_size_t page = 0;
    if (host_page_size(mach_task_self(), &page) != KERN_SUCCESS || page == 0) {
        long fallback = sysconf(_SC_PAGESIZE);
        if (fallback <= 0) return false;
        page = static_cast<vm_size_t>(fallback);
    }

    vm_address_t raw = reinterpret_cast<vm_address_t>(addr);
    vm_address_t start = raw & ~(static_cast<vm_address_t>(page) - 1);
    vm_address_t end = (raw + len + page - 1) & ~(static_cast<vm_address_t>(page) - 1);
    kern_return_t kr = vm_protect(mach_task_self(), start, end - start, FALSE,
                                  VM_PROT_READ | VM_PROT_WRITE | VM_PROT_EXECUTE | VM_PROT_COPY);
    return kr == KERN_SUCCESS;
}

bool InstallRedirect(Patch& p, uintptr_t targetAddr, void* hookFn) {
    if (!targetAddr || !hookFn) return false;
    if (!MakeWritable(reinterpret_cast<void*>(targetAddr), 16)) return false;

    p.addr = targetAddr;
    p.savedLen = 16;
    memcpy(p.saved, reinterpret_cast<void*>(targetAddr), 16);

    uint8_t veneer[16];
    reinterpret_cast<uint32_t*>(veneer)[0] = kLdrX16;
    reinterpret_cast<uint32_t*>(veneer)[1] = kBrX16;
    memcpy(veneer + 8, &hookFn, 8);

    memcpy(reinterpret_cast<void*>(targetAddr), veneer, 16);
    sys_icache_invalidate(reinterpret_cast<void*>(targetAddr), 16);
    p.installed = true;
    return true;
}

void RemovePatch(Patch& p) {
    if (!p.installed) return;
    if (MakeWritable(reinterpret_cast<void*>(p.addr), p.savedLen)) {
        memcpy(reinterpret_cast<void*>(p.addr), p.saved, p.savedLen);
        sys_icache_invalidate(reinterpret_cast<void*>(p.addr), p.savedLen);
    }
    p.installed = false;
}

} // namespace gw
