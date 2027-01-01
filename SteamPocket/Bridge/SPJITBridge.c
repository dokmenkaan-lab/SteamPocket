#include "SPJITBridge.h"

#include <CoreFoundation/CoreFoundation.h>
#include <TargetConditionals.h>
#include <libkern/OSCacheControl.h>
#include <mach/mach.h>
#include <mach/vm_map.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#if TARGET_OS_IPHONE
#include <os/proc.h>
#endif

#define SP_CS_OPS_STATUS 0
#define SP_CS_DEBUGGED 0x10000000

extern int csops(pid_t pid, unsigned int ops, void *useraddr, size_t usersize);

extern void *SecTaskCreateFromSelf(CFAllocatorRef allocator);
extern CFTypeRef SecTaskCopyValueForEntitlement(
    void *task,
    CFStringRef entitlement,
    CFErrorRef *error
);

static SPJITPoolInfo g_jit_pool = {
    .isReady = false,
    .isTXMDualMapped = false,
    .rxAddress = 0,
    .rwAddress = 0,
    .sizeBytes = 0,
    .lastSmokeTestResult = 0
};

static size_t sp_align_page_size(size_t requested) {
    long page = sysconf(_SC_PAGESIZE);
    size_t pageSize = page > 0 ? (size_t)page : 16384;
    if (requested < pageSize) {
        return pageSize;
    }
    return (requested + pageSize - 1) & ~(pageSize - 1);
}

pid_t sp_get_pid(void) {
    return getpid();
}

uint32_t sp_get_cs_flags(void) {
    uint32_t flags = 0;
    if (csops(getpid(), SP_CS_OPS_STATUS, &flags, sizeof(flags)) != 0) {
        return 0;
    }
    return flags;
}

bool sp_is_jit_enabled(void) {
    return (sp_get_cs_flags() & SP_CS_DEBUGGED) != 0;
}

bool sp_has_get_task_allow(void) {
    void *task = SecTaskCreateFromSelf(NULL);
    if (task == NULL) {
        return false;
    }

    CFTypeRef value = SecTaskCopyValueForEntitlement(
        task,
        CFSTR("get-task-allow"),
        NULL
    );
    bool allowed = (value != NULL && value == kCFBooleanTrue);

    if (value != NULL) {
        CFRelease(value);
    }
    CFRelease(task);
    return allowed;
}

bool sp_is_running_in_live_container(void) {
    const char *lcHome = getenv("LC_HOME_PATH");
    return lcHome != NULL && lcHome[0] != '\0';
}

bool sp_probe_map_jit_allocation(void) {
    if (g_jit_pool.isReady && g_jit_pool.rxAddress != 0) {
        return true;
    }
    if (!sp_is_jit_enabled()) {
        return false;
    }

    size_t mapLen = sp_align_page_size(16384);
    void *region = mmap(
        NULL,
        mapLen,
        PROT_READ | PROT_WRITE | PROT_EXEC,
        MAP_PRIVATE | MAP_ANONYMOUS | MAP_JIT,
        -1,
        0
    );

    if (region == MAP_FAILED) {
        return false;
    }

    munmap(region, mapLen);
    return true;
}

uint64_t sp_available_memory_bytes(void) {
#if TARGET_OS_IPHONE && !TARGET_OS_SIMULATOR
    return (uint64_t)os_proc_available_memory();
#else
    return 0;
#endif
}

bool sp_supports_ios26_txm_hooks(void) {
#if (defined(__arm64__) || defined(__aarch64__)) && !TARGET_OS_SIMULATOR
    return true;
#else
    return false;
#endif
}

#if (defined(__arm64__) || defined(__aarch64__)) && !TARGET_OS_SIMULATOR

__attribute__((noinline, optnone, naked))
void *sp_jit26_prepare_region(void *address, size_t length) {
    __asm__(
        "mov x16, #1\n"
        "brk #0xf00d\n"
        "ret\n"
    );
}

__attribute__((noinline, optnone, naked))
void sp_jit26_detach(void) {
    __asm__(
        "mov x16, #0\n"
        "brk #0xf00d\n"
        "ret\n"
    );
}

#else

void *sp_jit26_prepare_region(void *address, size_t length) {
    (void)length;
    return address;
}

void sp_jit26_detach(void) {
}

#endif

static bool sp_create_rw_alias(void *rxRegion, size_t alignedSize, vm_address_t *outRW) {
    vm_address_t rwAddr = 0;
    vm_prot_t curProt = VM_PROT_NONE;
    vm_prot_t maxProt = VM_PROT_NONE;

    kern_return_t kr = vm_remap(
        mach_task_self(),
        &rwAddr,
        (vm_size_t)alignedSize,
        0,
        VM_FLAGS_ANYWHERE,
        mach_task_self(),
        (vm_address_t)rxRegion,
        FALSE,
        &curProt,
        &maxProt,
        VM_INHERIT_NONE
    );

    if (kr != KERN_SUCCESS || rwAddr == 0) {
        return false;
    }

    kr = vm_protect(
        mach_task_self(),
        rwAddr,
        (vm_size_t)alignedSize,
        FALSE,
        VM_PROT_READ | VM_PROT_WRITE
    );

    if (kr != KERN_SUCCESS) {
        vm_deallocate(mach_task_self(), rwAddr, (vm_size_t)alignedSize);
        return false;
    }

    *outRW = rwAddr;
    return true;
}

bool sp_jit_prepare_txm_pool(size_t sizeBytes) {
    if (g_jit_pool.isReady && g_jit_pool.rxAddress != 0 && g_jit_pool.rwAddress != 0) {
        return true;
    }
    if (!sp_is_jit_enabled() || !sp_supports_ios26_txm_hooks()) {
        return false;
    }

    size_t alignedSize = sp_align_page_size(sizeBytes);
    void *rxRegion = sp_jit26_prepare_region(NULL, alignedSize);
    if (rxRegion == NULL) {
        sp_jit26_detach();
        return false;
    }

    vm_address_t rwAddr = 0;
    bool mappedRW = sp_create_rw_alias(rxRegion, alignedSize, &rwAddr);

    // Always detach the universal.js debugger session after preparing regions
    sp_jit26_detach();

    if (!mappedRW) {
        return false;
    }

    g_jit_pool.isReady = true;
    g_jit_pool.isTXMDualMapped = true;
    g_jit_pool.rxAddress = (uint64_t)(uintptr_t)rxRegion;
    g_jit_pool.rwAddress = (uint64_t)rwAddr;
    g_jit_pool.sizeBytes = (uint64_t)alignedSize;
    return true;
}

bool sp_jit_prepare_standard_pool(size_t sizeBytes) {
    if (g_jit_pool.isReady && g_jit_pool.rxAddress != 0 && g_jit_pool.rwAddress != 0) {
        return true;
    }
    if (!sp_is_jit_enabled()) {
        return false;
    }

    size_t alignedSize = sp_align_page_size(sizeBytes);
    void *rxRegion = mmap(
        NULL,
        alignedSize,
        PROT_READ | PROT_EXEC,
        MAP_PRIVATE | MAP_ANONYMOUS,
        -1,
        0
    );

    if (rxRegion != MAP_FAILED) {
        vm_address_t rwAddr = 0;
        if (sp_create_rw_alias(rxRegion, alignedSize, &rwAddr)) {
            g_jit_pool.isReady = true;
            g_jit_pool.isTXMDualMapped = false;
            g_jit_pool.rxAddress = (uint64_t)(uintptr_t)rxRegion;
            g_jit_pool.rwAddress = (uint64_t)rwAddr;
            g_jit_pool.sizeBytes = (uint64_t)alignedSize;
            return true;
        }
        munmap(rxRegion, alignedSize);
    }

    // Fallback: direct MAP_JIT RWX mapping for devices supporting unlocked RWX pages
    void *rwx = mmap(
        NULL,
        alignedSize,
        PROT_READ | PROT_WRITE | PROT_EXEC,
        MAP_PRIVATE | MAP_ANONYMOUS | MAP_JIT,
        -1,
        0
    );
    if (rwx == MAP_FAILED) {
        return false;
    }

    g_jit_pool.isReady = true;
    g_jit_pool.isTXMDualMapped = false;
    g_jit_pool.rxAddress = (uint64_t)(uintptr_t)rwx;
    g_jit_pool.rwAddress = (uint64_t)(uintptr_t)rwx;
    g_jit_pool.sizeBytes = (uint64_t)alignedSize;
    return true;
}

SPJITPoolInfo sp_jit_get_pool_info(void) {
    return g_jit_pool;
}

int32_t sp_jit_run_arm64_smoke_test(int32_t a, int32_t b) {
#if (defined(__arm64__) || defined(__aarch64__)) && !TARGET_OS_SIMULATOR
    if (!g_jit_pool.isReady || g_jit_pool.rxAddress == 0 || g_jit_pool.rwAddress == 0) {
        return -1;
    }

    // Real ARM64 machine code:
    //   0x0B010000 -> add w0, w0, w1
    //   0xD65F03C0 -> ret
    uint32_t code[2] = { 0x0B010000U, 0xD65F03C0U };
    void *rwPtr = (void *)(uintptr_t)g_jit_pool.rwAddress;
    void *rxPtr = (void *)(uintptr_t)g_jit_pool.rxAddress;

    memcpy(rwPtr, code, sizeof(code));
    sys_icache_invalidate(rxPtr, sizeof(code));

    typedef int32_t (*SPAddFn)(int32_t, int32_t);
    SPAddFn fn = (SPAddFn)rxPtr;
    int32_t result = fn(a, b);
    g_jit_pool.lastSmokeTestResult = result;
    return result;
#else
    (void)a;
    (void)b;
    return -1;
#endif
}
