#pragma once

/**
 * Unified PS4 Linux logger — C ABI for Orbis (C/C++) and the shared SoT format.
 *
 * Line format (same as shell ps4_boot_log / docs/PS4-BOOT-LOGS.md):
 *   [YYYY-MM-DD HH:MM:SS] [stage] message
 *
 * ONE durable body: ps4_log_sot_path() — never dual-append to a second log file.
 * Stages: orbis|app|init|splash|grow|watchdog|fail|desktop|timeline|console|heal|sync|tool
 *
 * Swift Mac tools: tools/PS4LinuxTools/.../Ps4Log.swift (same format).
 * Shell: ps4_boot_log in ps4-boot-paths.sh.
 */

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
  PS4_LOG_INFO = 0,
  PS4_LOG_WARN = 1,
  PS4_LOG_ERROR = 2
} Ps4LogLevel;

/** Canonical SoT path on Orbis (/data/linux/boot/ps4-boot.log). */
const char *ps4_log_sot_path(void);

/** Last successful append path (may equal SoT or a fallback). */
const char *ps4_log_active_path(void);

/**
 * Append one preformatted message to the SoT (and kernel log when available).
 * level prefixes WARN/ERROR into the message body when not INFO.
 * file/line optional (pass NULL / 0 to omit).
 */
void ps4_log_write(const char *stage, Ps4LogLevel level, const char *file, int line,
                   const char *message);

/** printf-style → SoT. Default stage "app" via macros. */
void ps4_log(const char *stage, Ps4LogLevel level, const char *fmt, ...);

void ps4_log_at(const char *stage, Ps4LogLevel level, const char *file, int line, const char *fmt,
                ...);

/** Truncate SoT + write header (Orbis RUN START). Mode 0666. */
void ps4_log_run_start(const char *header_line);

/** ERROR with errno/strerror (for APP_LOG_ERRNO). */
void ps4_log_errno(const char *stage, const char *file, int line, const char *context, int err_no);

#ifdef __cplusplus
}
#endif

/* --- Convenience macros (C and C++) --- */
#ifndef PS4_LOG_STAGE
#define PS4_LOG_STAGE "app"
#endif

#define PS4_LOG_INFO(...) ps4_log(PS4_LOG_STAGE, PS4_LOG_INFO, __VA_ARGS__)
#define PS4_LOG_WARN(...) ps4_log_at(PS4_LOG_STAGE, PS4_LOG_WARN, __FILE__, __LINE__, __VA_ARGS__)
#define PS4_LOG_ERROR(...) ps4_log_at(PS4_LOG_STAGE, PS4_LOG_ERROR, __FILE__, __LINE__, __VA_ARGS__)

/* Compat: existing launcher call sites → unified SoT */
#ifndef APP_LOG_INFO
#define APP_LOG_INFO(...) ps4_log("app", PS4_LOG_INFO, __VA_ARGS__)
#define APP_LOG_WARN(...) ps4_log_at("app", PS4_LOG_WARN, __FILE__, __LINE__, __VA_ARGS__)
#define APP_LOG_ERROR(...) ps4_log_at("app", PS4_LOG_ERROR, __FILE__, __LINE__, __VA_ARGS__)
#define APP_LOG_ERRNO(ctx, err) ps4_log_errno("app", __FILE__, __LINE__, (ctx), (err))
#endif
