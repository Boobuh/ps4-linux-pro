#ifndef APP_FILE_LOG_H
#define APP_FILE_LOG_H

#include "Ps4Log.h"

/**
 * Session helpers. All APP_LOG_* macros come from Ps4Log.h and append to the
 * unified boot SoT (ps4-boot.log) with stage=app.
 */
class AppFileLog {
public:
  static void InitSession();
  static const char *LogPath();

  /* Kept for any direct call sites — forward to Ps4Log */
  static void Info(const char *p_Format, ...);
  static void Warn(const char *p_File, int p_Line, const char *p_Format, ...);
  static void Error(const char *p_File, int p_Line, const char *p_Format, ...);
  static void ErrorErrno(const char *p_File, int p_Line, const char *p_Context, int p_Errno);
};

#endif
