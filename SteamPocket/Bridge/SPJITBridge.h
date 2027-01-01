#ifndef SPJITBridge_h
#define SPJITBridge_h

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    bool isReady;
    bool isTXMDualMapped;
    uint64_t rxAddress;
    uint64_t rwAddress;
    uint64_t sizeBytes;
    int32_t lastSmokeTestResult;
} SPJITPoolInfo;

/// Returns current process ID.
pid_t sp_get_pid(void);

/// Reads raw Darwin code-signing flags via csops(CS_OPS_STATUS).
uint32_t sp_get_cs_flags(void);

/// Returns true when CS_DEBUGGED (0x10000000) is set on this process.
bool sp_is_jit_enabled(void);

/// Checks whether this binary is signed with the get-task-allow entitlement.
bool sp_has_get_task_allow(void);

/// Returns true if running inside LiveContainer (LC_HOME_PATH env var present).
bool sp_is_running_in_live_container(void);

/// Safely probes whether MAP_JIT anonymous RX/RWX page mapping succeeds.
bool sp_probe_map_jit_allocation(void);

/// Returns estimated bytes remaining before iOS Jetsam terminates the app (0 if unavailable).
uint64_t sp_available_memory_bytes(void);

/// Returns true when running on an ARM64 device capable of iOS 26/27 TXM universal JIT hooks.
bool sp_supports_ios26_txm_hooks(void);

/// Invokes the StikDebug / StikJIT iOS 26+ universal.js prepare-region breakpoint.
void *sp_jit26_prepare_region(void *address, size_t length);

/// Invokes the StikDebug / StikJIT iOS 26+ universal.js detach breakpoint.
void sp_jit26_detach(void);

/// Prepares a dual-mapped W^X RX+RW JIT memory pool via the universal.js TXM protocol
/// and cleanly detaches the attached debugger script.
/// Caller MUST verify CS_DEBUGGED is active and universal.js is attached before invoking.
bool sp_jit_prepare_txm_pool(size_t sizeBytes);

/// Prepares a standard MAP_JIT / W^X dual-mapped pool for non-TXM iOS devices once CS_DEBUGGED is set.
bool sp_jit_prepare_standard_pool(size_t sizeBytes);

/// Returns current JIT memory pool status and addresses.
SPJITPoolInfo sp_jit_get_pool_info(void);

/// Emits real ARM64 machine code (`add w0, w0, w1; ret`) into the active JIT pool,
/// invalidates the instruction cache, executes it, and returns the computed result (or -1 on error).
int32_t sp_jit_run_arm64_smoke_test(int32_t a, int32_t b);

#ifdef __cplusplus
}
#endif

#endif /* SPJITBridge_h */
