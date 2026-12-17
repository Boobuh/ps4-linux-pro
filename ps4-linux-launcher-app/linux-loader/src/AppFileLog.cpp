#include "AppFileLog.h"

#include "BuildVersion.h"
#include "Ps4Log.h"

#include <cstdarg>
#include <cstdio>

const char *AppFileLog::LogPath() { return ps4_log_active_path(); }

void AppFileLog::InitSession() {
  ps4_log_write("app", PS4_LOG_INFO, nullptr, 0, "======== PS4 Linux session (guest) ========");
  Info("======== PS4 Linux app session start PKG v%s APP %s ========", PS4_LINUX_PKG_VERSION,
       PS4_LINUX_PKG_APP_VER);
}

void AppFileLog::Info(const char *p_Format, ...) {
  char buf[2048];
  std::va_list args;
  va_start(args, p_Format);
  std::vsnprintf(buf, sizeof(buf), p_Format, args);
  va_end(args);
  buf[sizeof(buf) - 1] = '\0';
  ps4_log_write("app", PS4_LOG_INFO, nullptr, 0, buf);
}

void AppFileLog::Warn(const char *p_File, int p_Line, const char *p_Format, ...) {
  char buf[2048];
  std::va_list args;
  va_start(args, p_Format);
  std::vsnprintf(buf, sizeof(buf), p_Format, args);
  va_end(args);
  buf[sizeof(buf) - 1] = '\0';
  ps4_log_write("app", PS4_LOG_WARN, p_File, p_Line, buf);
}

void AppFileLog::Error(const char *p_File, int p_Line, const char *p_Format, ...) {
  char buf[2048];
  std::va_list args;
  va_start(args, p_Format);
  std::vsnprintf(buf, sizeof(buf), p_Format, args);
  va_end(args);
  buf[sizeof(buf) - 1] = '\0';
  ps4_log_write("app", PS4_LOG_ERROR, p_File, p_Line, buf);
}

void AppFileLog::ErrorErrno(const char *p_File, int p_Line, const char *p_Context, int p_Errno) {
  ps4_log_errno("app", p_File, p_Line, p_Context, p_Errno);
}
