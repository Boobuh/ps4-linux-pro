#include "HttpsDownload.h"

#include <cstdio>
#include <cstring>
#include <string>

#include <orbis/Http.h>
#include <orbis/Net.h>
#include <orbis/Ssl.h>
#include <orbis/_types/http.h>

#include "AppFileLog.h"
#include "Utility.h"

namespace {

struct HttpSession {
  int netPool = -1;
  int httpCtx = -1;
  int tmpl = -1;
  int conn = -1;
  int req = -1;
  bool netInit = false;
  bool sslInit = false;
};

void CloseRequest(HttpSession &s) {
  if (s.req >= 0) {
    sceHttpDeleteRequest(s.req);
    s.req = -1;
  }
  if (s.conn >= 0) {
    sceHttpDeleteConnection(s.conn);
    s.conn = -1;
  }
  if (s.tmpl >= 0) {
    sceHttpDeleteTemplate(s.tmpl);
    s.tmpl = -1;
  }
}

void ShutdownHttp(HttpSession &s) {
  CloseRequest(s);
  if (s.httpCtx >= 0) {
    sceHttpTerm(s.httpCtx);
    s.httpCtx = -1;
  }
  if (s.sslInit) {
    sceSslTerm();
    s.sslInit = false;
  }
  if (s.netPool >= 0) {
    sceNetPoolDestroy(s.netPool);
    s.netPool = -1;
  }
  // Do not sceNetTerm — Orbis system / other app code may own net.
  s.netInit = false;
}

bool StartGet(HttpSession &s, const char *url, std::string &err) {
  s.netPool = sceNetPoolCreate("ps4linux_dl", 256 * 1024, 0);
  if (s.netPool < 0) {
    err = "sceNetPoolCreate failed";
    return false;
  }
  // Already-initialized network is normal on Orbis; ignore failure.
  (void)sceNetInit();
  s.netInit = true;

  const int sslCtx = sceSslInit(SSL_POOLSIZE);
  if (sslCtx < 0) {
    err = "sceSslInit failed";
    return false;
  }
  s.sslInit = true;

  s.httpCtx = sceHttpInit(s.netPool, sslCtx, LIBHTTP_POOLSIZE);
  if (s.httpCtx < 0) {
    err = "sceHttpInit failed";
    return false;
  }

  // 4th arg = proxy (0 = no proxy). Redirects handled by libhttp + CreateRequestWithURL.
  s.tmpl = sceHttpCreateTemplate(s.httpCtx, "PS4Linux-dl/1.0", ORBIS_HTTP_VERSION_1_1, 0);
  if (s.tmpl < 0) {
    err = "sceHttpCreateTemplate failed";
    return false;
  }

  s.conn = sceHttpCreateConnectionWithURL(s.tmpl, url, true);
  if (s.conn < 0) {
    err = "sceHttpCreateConnectionWithURL failed";
    return false;
  }

  // Full URL request (GitHub release redirects) — preferred over empty-path CreateRequest2.
  s.req = sceHttpCreateRequestWithURL2(s.conn, "GET", url, 0);
  if (s.req < 0) {
    s.req = sceHttpCreateRequestWithURL(s.conn, ORBIS_METHOD_GET, url, 0);
  }
  if (s.req < 0) {
    err = "sceHttpCreateRequestWithURL failed";
    return false;
  }

  sceHttpAddRequestHeader(s.req, "Accept-Encoding", "identity", 0);
  sceHttpAddRequestHeader(s.req, "User-Agent", "PS4Linux-dl/1.0", 0);
  sceHttpSetConnectTimeOut(s.req, 60 * 1000 * 1000);

  if (sceHttpSendRequest(s.req, nullptr, 0) < 0) {
    err = "sceHttpSendRequest failed";
    return false;
  }

  int status = 0;
  if (sceHttpGetStatusCode(s.req, &status) < 0) {
    err = "sceHttpGetStatusCode failed";
    return false;
  }
  // 200 OK, 206 Partial — after redirects GitHub should land on 200.
  if (status != 200 && status != 206) {
    char buf[96];
    std::snprintf(buf, sizeof(buf), "HTTP status %d (expected 200)", status);
    err = buf;
    return false;
  }
  return true;
}

} // namespace

namespace HttpsDownload {

HttpsDownloadResult ToFile(const char *url, const char *destPath, int64_t minBytes, int64_t maxBytes) {
  HttpsDownloadResult out;
  if (url == nullptr || url[0] == '\0' || destPath == nullptr || destPath[0] == '\0') {
    out.error = "Invalid download URL/path";
    return out;
  }

  if (!Utility::EnsureParentDirFullPerms(destPath)) {
    out.error = "Could not create destination directory";
    return out;
  }

  const std::string partPath = std::string(destPath) + ".part";
  APP_LOG_INFO("HttpsDownload: %s -> %s", url, destPath);

  HttpSession session;
  std::string err;
  if (!StartGet(session, url, err)) {
    out.error = err;
    ShutdownHttp(session);
    return out;
  }

  FILE *f = std::fopen(partPath.c_str(), "wb");
  if (f == nullptr) {
    out.error = "Could not open temp file for write";
    ShutdownHttp(session);
    return out;
  }

  unsigned char buf[128 * 1024];
  int64_t total = 0;
  for (;;) {
    const int n = sceHttpReadData(session.req, buf, sizeof(buf));
    if (n == 0) {
      break;
    }
    if (n < 0) {
      out.error = "sceHttpReadData failed";
      std::fclose(f);
      std::remove(partPath.c_str());
      ShutdownHttp(session);
      return out;
    }
    if (std::fwrite(buf, 1, static_cast<size_t>(n), f) != static_cast<size_t>(n)) {
      out.error = "Disk write failed";
      std::fclose(f);
      std::remove(partPath.c_str());
      ShutdownHttp(session);
      return out;
    }
    total += n;
    if (maxBytes > 0 && total > maxBytes) {
      out.error = "Download larger than expected (abort)";
      std::fclose(f);
      std::remove(partPath.c_str());
      ShutdownHttp(session);
      return out;
    }
  }
  std::fclose(f);
  ShutdownHttp(session);

  if (minBytes > 0 && total < minBytes) {
    out.error = "Download too small — check network";
    std::remove(partPath.c_str());
    return out;
  }

  std::remove(destPath);
  if (std::rename(partPath.c_str(), destPath) != 0) {
    out.error = "Could not install file (rename failed)";
    return out;
  }

  out.ok = true;
  out.bytesWritten = total;
  APP_LOG_INFO("HttpsDownload OK %lld bytes", static_cast<long long>(total));
  return out;
}

} // namespace HttpsDownload
