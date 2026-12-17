#include "BootTrace.h"

#include "BuildVersion.h"
#include "Ps4Log.h"

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

/* Step breadcrumb only (not a second boot-log body). */
static const char *kStepLogPath = "/data/linux/boot/ps4-linux-last-run.txt";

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
    (void)mkdir(dir, 0777);
    *p = '/';
  }
  (void)mkdir(dir, 0777);
}

static void write_step_file(const char *line) {
  int fd;

  if (line == NULL) {
    return;
  }
  ensure_parent(kStepLogPath);
  fd = open(kStepLogPath, O_WRONLY | O_CREAT | O_APPEND, 0666);
  if (fd < 0) {
    return;
  }
  (void)fchmod(fd, 0666);
  (void)write(fd, line, strlen(line));
  (void)write(fd, "\n", 1);
  (void)fsync(fd);
  close(fd);
}

__attribute__((constructor(1))) static void bootTraceEarliest(void) {
  const char *line = "EARLY constructor (priority 1)\n";
  (void)write(1, line, strlen(line));
  /* Tiny early crumbs only — durable boot traffic goes through Ps4Log after RUN START */
  ensure_parent("/user/data/ps4-linux-early.txt");
  {
    int fd = open("/user/data/ps4-linux-early.txt", O_WRONLY | O_CREAT | O_APPEND, 0666);
    if (fd >= 0) {
      (void)write(fd, "EARLY constructor (priority 1)\n", 31);
      close(fd);
    }
  }
}

__attribute__((constructor(100))) static void bootTraceRunStart(void) {
  char header[256];
  int fd;

  (void)snprintf(header, sizeof(header),
                 "===== RUN START (orbis) pkg v%s build %s APP %s =====", PS4_LINUX_PKG_VERSION,
                 PS4_LINUX_PKG_BUILD, PS4_LINUX_PKG_APP_VER);
  ps4_log_run_start(header);

  /* Reset last-run step file (diagnostic only) */
  ensure_parent(kStepLogPath);
  fd = open(kStepLogPath, O_WRONLY | O_CREAT | O_TRUNC, 0666);
  if (fd >= 0) {
    (void)fchmod(fd, 0666);
    (void)write(fd, header, strlen(header));
    (void)write(fd, "\n", 1);
    (void)fsync(fd);
    close(fd);
  }
}

__attribute__((constructor(101))) static void bootTraceProcessStart(void) {
  bootTrace("app: process start (constructor, before main)");
}

void bootTraceStep(const char *step) {
  char line[384];

  if (step == NULL) {
    return;
  }
  (void)snprintf(line, sizeof(line), "step: %s [v%s]", step, PS4_LINUX_PKG_VERSION);
  bootTrace(line);
  write_step_file(line);
}

void bootTrace(const char *message) {
  if (message == NULL) {
    return;
  }
  ps4_log_write("orbis", PS4_LOG_INFO, NULL, 0, message);
}

const char *bootTraceLogPath(void) { return ps4_log_sot_path(); }
