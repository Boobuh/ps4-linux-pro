#ifndef HTTPS_DOWNLOAD_H
#define HTTPS_DOWNLOAD_H

#include <cstdint>
#include <string>

struct HttpsDownloadResult {
  bool ok = false;
  std::string error;
  int64_t bytesWritten = 0;
};

namespace HttpsDownload {
/// GET `url` → write `destPath` atomically (.part then rename).
/// `minBytes`/`maxBytes` 0 = no check. Oversize aborts.
HttpsDownloadResult ToFile(const char *url, const char *destPath, int64_t minBytes, int64_t maxBytes);
} // namespace HttpsDownload

#endif
