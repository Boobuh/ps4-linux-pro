#include "KernelDownload.h"

#include <cstdio>
#include <cstring>
#include <string>

#include <orbis/Http.h>
#include <orbis/Net.h>
#include <orbis/Ssl.h>
#include <orbis/_types/http.h>

#include "AppFileLog.h"
#include "LinuxBootStackCheck.h"
#include "Utility.h"

namespace {

static constexpr const char *kUserBzImagePath = "/user/system/boot/bzImage";
static constexpr const char *kUserKernelIdPath = "/user/system/boot/ps4-kernel-id.txt";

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
  if (s.netInit) {
    sceNetTerm();
    s.netInit = false;
  }
}

bool StartGet(HttpSession &s, const char *url, std::string &err) {
  s.netPool = sceNetPoolCreate("ps4linux_dl", 256 * 1024, 0);
  if (s.netPool < 0) {
    err = "sceNetPoolCreate failed";
    return false;
  }
  if (sceNetInit() < 0) {
    err = "sceNetInit failed — check PS4 network";
    return false;
  }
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

  s.tmpl = sceHttpCreateTemplate(s.httpCtx, "PS4Linux-kernel-dl/1.0", ORBIS_HTTP_VERSION_1_1, 0);
  if (s.tmpl < 0) {
    err = "sceHttpCreateTemplate failed";
    return false;
  }

  s.conn = sceHttpCreateConnectionWithURL(s.tmpl, url, true);
  if (s.conn < 0) {
    err = "sceHttpCreateConnectionWithURL failed";
    return false;
  }

  s.req = sceHttpCreateRequest2(s.conn, "GET", "", 0);
  if (s.req < 0) {
    err = "sceHttpCreateRequest2 failed";
    return false;
  }

  sceHttpSetConnectTimeOut(s.req, 60 * 1000 * 1000);

  if (sceHttpSendRequest(s.req, nullptr, 0) < 0) {
    err = "sceHttpSendRequest failed";
    return false;
  }

  int status = 0;
  if (sceHttpGetStatusCode(s.req, &status) < 0 || status != 200) {
    char buf[96];
    std::snprintf(buf, sizeof(buf), "HTTP status %d (expected 200)", status);
    err = buf;
    return false;
  }
  return true;
}

bool CopyFile(const char *src, const char *dst, std::string &err) {
  FILE *in = std::fopen(src, "rb");
  if (in == nullptr) {
    err = "Mirror open source failed";
    return false;
  }
  const std::string part = std::string(dst) + ".part";
  FILE *out = std::fopen(part.c_str(), "wb");
  if (out == nullptr) {
    std::fclose(in);
    err = "Mirror open dest failed";
    return false;
  }
  unsigned char buf[128 * 1024];
  for (;;) {
    const size_t n = std::fread(buf, 1, sizeof(buf), in);
    if (n == 0) {
      break;
    }
    if (std::fwrite(buf, 1, n, out) != n) {
      std::fclose(in);
      std::fclose(out);
      std::remove(part.c_str());
      err = "Mirror write failed";
      return false;
    }
  }
  std::fclose(in);
  std::fclose(out);
  std::remove(dst);
  if (std::rename(part.c_str(), dst) != 0) {
    err = "Mirror rename failed";
    return false;
  }
  return true;
}

void WriteKernelId(const char *path, const char *id) {
  if (path == nullptr || id == nullptr) {
    return;
  }
  Utility::EnsureParentDirFullPerms(path);
  FILE *meta = std::fopen(path, "w");
  if (meta != nullptr) {
    std::fprintf(meta, "%s\n", id);
    std::fclose(meta);
  }
}

} // namespace

namespace KernelDownload {

KernelDownloadResult DownloadEntry(const KernelCatalogEntry &entry) {
  KernelDownloadResult out;
  if (entry.url == nullptr || entry.destPath == nullptr) {
    out.error = "Invalid catalog entry";
    return out;
  }

  APP_LOG_INFO("KernelDownload: %s -> %s (+ mirror user slot)", entry.id, entry.destPath);

  if (!Utility::EnsureParentDirFullPerms(entry.destPath)) {
    out.error = "Could not create /data/linux/boot/";
    return out;
  }
  Utility::EnsureParentDirFullPerms(kUserBzImagePath);

  const std::string partPath = std::string(entry.destPath) + ".part";

  HttpSession session;
  std::string err;
  if (!StartGet(session, entry.url, err)) {
    out.error = err;
    ShutdownHttp(session);
    return out;
  }

  FILE *f = std::fopen(partPath.c_str(), "wb");
  if (f == nullptr) {
    out.error = "Could not open temp file (need write under /data/linux/boot/)";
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
    if (entry.maxBytes > 0 && total > entry.maxBytes) {
      out.error = "Download larger than expected (abort)";
      std::fclose(f);
      std::remove(partPath.c_str());
      ShutdownHttp(session);
      return out;
    }
  }
  std::fclose(f);
  ShutdownHttp(session);

  if (entry.minBytes > 0 && total < entry.minBytes) {
    out.error = "Download too small — check network";
    std::remove(partPath.c_str());
    return out;
  }
  if (entry.expectedBytes > 0 && total != entry.expectedBytes) {
    char msg[128];
    std::snprintf(msg, sizeof(msg), "Size %lld B (expected %lld)", static_cast<long long>(total),
                  static_cast<long long>(entry.expectedBytes));
    APP_LOG_WARN("KernelDownload: %s — keeping file", msg);
  }

  std::remove(entry.destPath);
  if (std::rename(partPath.c_str(), entry.destPath) != 0) {
    out.error = "Could not install bzImage (rename failed)";
    return out;
  }

  // Dual-slot mirror (same layout Mac sync uses).
  std::string mirrorErr;
  if (!CopyFile(entry.destPath, kUserBzImagePath, mirrorErr)) {
    APP_LOG_WARN("KernelDownload: user-slot mirror failed: %s", mirrorErr.c_str());
  } else {
    APP_LOG_INFO("KernelDownload: mirrored to %s", kUserBzImagePath);
  }

  WriteKernelId(BootStackStatus::kKernelIdPath, entry.id);
  WriteKernelId(kUserKernelIdPath, entry.id);

  out.ok = true;
  out.bytesWritten = total;
  APP_LOG_INFO("KernelDownload OK %lld bytes kernel=%s", static_cast<long long>(total), entry.id);
  return out;
}

} // namespace KernelDownload
