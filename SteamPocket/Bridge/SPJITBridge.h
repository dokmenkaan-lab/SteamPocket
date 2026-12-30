#ifndef SPJITBridge_h
#define SPJITBridge_h

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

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
/// Only invokes mmap(MAP_JIT) when CS_DEBUGGED is active to avoid sandbox faults.
bool sp_probe_map_jit_allocation(void);

/// Returns estimated bytes remaining before iOS Jetsam terminates the app (0 if unavailable).
uint64_t sp_available_memory_bytes(void);

/// Returns true when running on an ARM64 device capable of iOS 26 TXM universal JIT hooks.
bool sp_supports_ios26_txm_hooks(void);

/// Invokes the StikDebug / StikJIT iOS 26 universal.js prepare-region breakpoint.
/// Caller MUST verify sp_is_jit_enabled() == true and an active TXM script before calling.
void *sp_jit26_prepare_region(void *address, size_t length);

/// Invokes the StikDebug / StikJIT iOS 26 universal.js detach breakpoint.
/// Caller MUST verify sp_is_jit_enabled() == true and an active TXM script before calling.
void sp_jit26_detach(void);

#ifdef __cplusplus
}
#endif

#endif /* SPJITBridge_h */
