#include "Ps4Log.h"

#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include "libLog.h"

/* Orbis SoT — Linux continues the same file under /ps4hdd after kexec (symlink aliases). */
static const char *kSoT = "/data/linux/boot/ps4-boot.log";
static const char *kSoTUser = "/user/system/boot/ps4-boot.log";
static const char *g_ActivePath = NULL;

const char *ps4_log_sot_path(void) { return kSoT; }

const char *ps4_log_active_path(void) {
  return g_ActivePath != NULL ? g_ActivePath : kSoT;
}

static void ensure_parent(const char *filePath) {
  char dir[512];
  char *slash;
  char *p;

  if (filePath == NULL) {
    return;
  }
  (void)snprintf(dir, sizeof(dir), "%s", filePath);
  slash = strrchr(dir, '/');
  if (slash == NULL || slash == dir) {
    return;
  }
  *slash = '\0';
  for (p = dir + 1; *p != '\0'; p++) {
    if (*p != '/') {
      continue;
    }
    *p = '\0';
    if (mkdir(dir, 0777) != 0 && errno != EEXIST) {
      *p = '/';
      continue;
    }
    *p = '/';
  }
  (void)mkdir(dir, 0777);
}

static void stamp_now(char *out, size_t out_sz) {
  time_t now;
  struct tm tm_buf;
  struct tm *tm_ptr;

  if (out == NULL || out_sz < 8) {
    return;
  }
  out[0] = '\0';
  now = time(NULL);
  if (now <= 0) {
    (void)snprintf(out, out_sz, "0000-00-00 00:00:00");
    return;
  }
#if defined(_POSIX_THREAD_SAFE_FUNCTIONS) || defined(__FreeBSD__) || defined(__APPLE__)
  tm_ptr = localtime_r(&now, &tm_buf);
#else
  tm_ptr = localtime(&now);
  if (tm_ptr != NULL) {
    tm_buf = *tm_ptr;
    tm_ptr = &tm_buf;
  }
#endif
  if (tm_ptr == NULL || strftime(out, out_sz, "%Y-%m-%d %H:%M:%S", tm_ptr) == 0) {
    (void)snprintf(out, out_sz, "0000-00-00 00:00:00");
  }
}

static int append_raw(const char *path, const char *line) {
  int fd;
  size_t n;

  if (path == NULL || line == NULL) {
    return -1;
  }
  ensure_parent(path);
  fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0666);
  if (fd < 0) {
    return -1;
  }
  (void)fchmod(fd, 0666);
  n = strlen(line);
  if (write(fd, line, n) != (ssize_t)n) {
    close(fd);
    return -1;
  }
  if (write(fd, "\n", 1) != 1) {
    close(fd);
    return -1;
  }
  (void)fsync(fd);
  close(fd);
  return 0;
}

void ps4_log_write(const char *stage, Ps4LogLevel level, const char *file, int line,
                   const char *message) {
  char ts[40];
  char body[2200];
  char out[2400];
  const char *st;
  const char *lvl;
  int kernel_level;

  if (message == NULL) {
    return;
  }
  st = (stage != NULL && stage[0] != '\0') ? stage : "app";
  stamp_now(ts, sizeof(ts));

  switch (level) {
  case PS4_LOG_WARN:
    lvl = "WARN ";
    kernel_level = LL_Warn;
    break;
  case PS4_LOG_ERROR:
    lvl = "ERROR ";
    kernel_level = LL_Error;
    break;
  default:
    lvl = "";
    kernel_level = LL_Info;
    break;
  }

  if (file != NULL && line > 0) {
    (void)snprintf(body, sizeof(body), "%s%s:%d: %s", lvl, file, line, message);
  } else if (lvl[0] != '\0') {
    (void)snprintf(body, sizeof(body), "%s%s", lvl, message);
  } else {
    (void)snprintf(body, sizeof(body), "%s", message);
  }

  (void)snprintf(out, sizeof(out), "[%s] [%s] %s", ts, st, body);

  /* Kernel ring (GoldHEN) — best-effort */
  logKernel(kernel_level, "%s", out);

  /* Dual-slot: GoldHEN FTP cannot read /data/linux/boot/ps4-boot.log (550).
   * Always mirror /user so post-mortem after a no-signal kexec still has lines. */
  {
    const int dataOk = append_raw(kSoT, out);
    const int userOk = append_raw(kSoTUser, out);
    if (dataOk == 0) {
      g_ActivePath = kSoT;
      return;
    }
    if (userOk == 0) {
      g_ActivePath = kSoTUser;
      return;
    }
  }
  logKernel(LL_Warn, "ps4_log: SoT append failed stage=%s", st);
}

void ps4_log(const char *stage, Ps4LogLevel level, const char *fmt, ...) {
  char buf[2048];
  va_list args;

  if (fmt == NULL) {
    return;
  }
  va_start(args, fmt);
  (void)vsnprintf(buf, sizeof(buf), fmt, args);
  va_end(args);
  buf[sizeof(buf) - 1] = '\0';
  ps4_log_write(stage, level, NULL, 0, buf);
}

void ps4_log_at(const char *stage, Ps4LogLevel level, const char *file, int line, const char *fmt,
                ...) {
  char buf[2048];
  va_list args;

  if (fmt == NULL) {
    return;
  }
  va_start(args, fmt);
  (void)vsnprintf(buf, sizeof(buf), fmt, args);
  va_end(args);
  buf[sizeof(buf) - 1] = '\0';
  ps4_log_write(stage, level, file, line, buf);
}

void ps4_log_run_start(const char *header_line) {
  int fd;
  const char *hdr;

  hdr = (header_line != NULL) ? header_line : "===== RUN START =====";
  ensure_parent(kSoT);
  fd = open(kSoT, O_WRONLY | O_CREAT | O_TRUNC, 0666);
  if (fd < 0) {
    ensure_parent(kSoTUser);
    fd = open(kSoTUser, O_WRONLY | O_CREAT | O_TRUNC, 0666);
    if (fd >= 0) {
      g_ActivePath = kSoTUser;
    }
  } else {
    g_ActivePath = kSoT;
  }
  if (fd >= 0) {
    (void)fchmod(fd, 0666);
    (void)write(fd, hdr, strlen(hdr));
    (void)write(fd, "\n", 1);
    (void)fsync(fd);
    close(fd);
  }
  logKernel(LL_Info, "%s", hdr);
}

void ps4_log_errno(const char *stage, const char *file, int line, const char *context, int err_no) {
  const char *err_msg;

  err_msg = strerror(err_no);
  if (err_msg == NULL) {
    err_msg = "unknown";
  }
  ps4_log_at(stage, PS4_LOG_ERROR, file, line, "%s (errno=%d %s)",
             context != NULL ? context : "error", err_no, err_msg);
}
