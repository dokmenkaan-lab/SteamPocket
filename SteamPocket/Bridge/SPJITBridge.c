#include "SPJITBridge.h"

#include <CoreFoundation/CoreFoundation.h>
#include <TargetConditionals.h>
#include <stdlib.h>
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
    if (!sp_is_jit_enabled()) {
        return false;
    }

    long pageSize = sysconf(_SC_PAGESIZE);
    size_t mapLen = pageSize > 0 ? (size_t)pageSize : 16384;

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
