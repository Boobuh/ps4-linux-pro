#include "KernelDownload.h"

#include <dirent.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "AppFileLog.h"
#include "HttpsDownload.h"
#include "LinuxBootStackCheck.h"
#include "Utility.h"

namespace {

static constexpr int64_t kMinKernelBytes = 7'000'000;
static constexpr int64_t kMaxKernelBytes = 25'000'000;

bool copyFile(const char *src, const char *dst, std::string &err) {
  FILE *in = std::fopen(src, "rb");
  if (in == nullptr) {
    err = "Mirror open source failed";
    return false;
  }
  const std::string part = std::string(dst) + ".part";
  Utility::EnsureParentDirFullPerms(dst);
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

void writeKernelId(const char *path, const char *id) {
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

std::string readFirstLine(const char *path) {
  std::string raw;
  if (!Utility::ReadTextFile(path, raw) || raw.empty()) {
    return {};
  }
  size_t end = raw.find('\n');
  if (end == std::string::npos) {
    end = raw.size();
  }
  std::string line = raw.substr(0, end);
  while (!line.empty() && (line.back() == '\r' || line.back() == ' ')) {
    line.pop_back();
  }
  return line;
}

std::string namedPathForId(const char *id) {
  std::string safe = id && id[0] ? id : "kernel";
  for (char &c : safe) {
    if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' ||
          c == '_' || c == '.')) {
      c = '-';
    }
  }
  return std::string(KernelDownload::kBootDir) + "/bzImage-" + safe;
}

bool looksLikeBzImageName(const char *name) {
  if (name == nullptr) {
    return false;
  }
  if (std::strcmp(name, "bzImage") == 0) {
    return true;
  }
  if (std::strncmp(name, "bzImage-", 8) == 0 || std::strncmp(name, "bzImage_", 8) == 0) {
    return true;
  }
  return std::strncmp(name, "bzImage.", 8) == 0;
}

std::string idFromFileName(const char *name) {
  if (name == nullptr) {
    return {};
  }
  if (std::strcmp(name, "bzImage") == 0) {
    return "active";
  }
  if (std::strncmp(name, "bzImage-", 8) == 0 || std::strncmp(name, "bzImage_", 8) == 0 ||
      std::strncmp(name, "bzImage.", 8) == 0) {
    return std::string(name + 8);
  }
  return name;
}

void appendUnique(std::vector<KernelOption> &out, KernelOption &&opt) {
  for (const auto &e : out) {
    if (e.id == opt.id || e.path == opt.path) {
      return;
    }
  }
  out.push_back(std::move(opt));
}

KernelOption optionFromCatalog(const KernelCatalogEntry &e) {
  KernelOption o;
  o.id = e.id ? e.id : "";
  o.title = e.title ? e.title : o.id;
  o.path = namedPathForId(e.id);
  o.url = e.url ? e.url : "";
  o.minBytes = e.minBytes > 0 ? e.minBytes : kMinKernelBytes;
  o.maxBytes = e.maxBytes > 0 ? e.maxBytes : kMaxKernelBytes;
  o.expectedBytes = e.expectedBytes;
  o.recommended = e.recommended;
  o.releasedYmd = e.releasedYmd;
  o.canDownload = e.url != nullptr && e.url[0] != '\0';
  const int64_t sz = Utility::FileSizeBytes(o.path.c_str());
  if (sz >= 0) {
    o.bytes = sz;
    o.onDisk = true;
  } else {
    // Also treat active bzImage as on-disk for this id when ids match.
    const std::string activeId = KernelDownload::ActiveId();
    if (!activeId.empty() && activeId == o.id) {
      const int64_t asz = Utility::FileSizeBytes(KernelDownload::kActivePath);
      if (asz >= 0) {
        o.path = KernelDownload::kActivePath;
        o.bytes = asz;
        o.onDisk = true;
      }
    }
  }
  return o;
}

void scanDir(const char *dir, std::vector<KernelOption> &out) {
  DIR *d = opendir(dir);
  if (!d) {
    return;
  }
  while (dirent *ent = readdir(d)) {
    if (!looksLikeBzImageName(ent->d_name)) {
      continue;
    }
    const std::string path = std::string(dir) + "/" + ent->d_name;
    const int64_t sz = Utility::FileSizeBytes(path.c_str());
    if (sz < kMinKernelBytes) {
      continue;
    }
    KernelOption o;
    o.id = idFromFileName(ent->d_name);
    o.path = path;
    o.bytes = sz;
    o.onDisk = true;
    o.minBytes = kMinKernelBytes;
    o.maxBytes = kMaxKernelBytes;
    char title[160];
    std::snprintf(title, sizeof(title), "%s (%lld B)", ent->d_name, static_cast<long long>(sz));
    o.title = title;
    appendUnique(out, std::move(o));
  }
  closedir(d);
}

void loadExtraCatalog(std::vector<KernelOption> &out, SouthbridgeKind sb) {
  std::string raw;
  if (!Utility::ReadTextFile(KernelDownload::kExtraCatalogPath, raw) || raw.empty()) {
    const std::string userCat = std::string(KernelDownload::kUserBootDir) + "/ps4-kernel-catalog.txt";
    if (!Utility::ReadTextFile(userCat.c_str(), raw) || raw.empty()) {
      return;
    }
  }
  // id|title|url|filename|min|max|sb_mask
  size_t pos = 0;
  while (pos < raw.size()) {
    size_t end = raw.find('\n', pos);
    if (end == std::string::npos) {
      end = raw.size();
    }
    std::string line = raw.substr(pos, end - pos);
    pos = end + 1;
    while (!line.empty() && (line.back() == '\r' || line.back() == ' ')) {
      line.pop_back();
    }
    if (line.empty() || line[0] == '#') {
      continue;
    }
    std::string fields[7];
    size_t f = 0, start = 0;
    for (; f < 7; f++) {
      size_t bar = line.find('|', start);
      if (bar == std::string::npos) {
        fields[f] = line.substr(start);
        f++;
        break;
      }
      fields[f] = line.substr(start, bar - start);
      start = bar + 1;
    }
    if (fields[0].empty()) {
      continue;
    }
    if (!fields[6].empty()) {
      const unsigned mask = static_cast<unsigned>(std::strtoul(fields[6].c_str(), nullptr, 0));
      if (sb != SouthbridgeKind::Unknown && mask != 0 &&
          (mask & KernelCatalog::MaskForSouthbridge(sb)) == 0) {
        continue;
      }
    }
    KernelOption o;
    o.id = fields[0];
    o.title = fields[1].empty() ? fields[0] : fields[1];
    o.url = fields[2];
    if (!fields[3].empty()) {
      o.path = std::string(KernelDownload::kBootDir) + "/" + fields[3];
    } else {
      o.path = namedPathForId(o.id.c_str());
    }
    o.minBytes = fields[4].empty() ? kMinKernelBytes : std::atoll(fields[4].c_str());
    o.maxBytes = fields[5].empty() ? kMaxKernelBytes : std::atoll(fields[5].c_str());
    o.canDownload = !o.url.empty();
    const int64_t sz = Utility::FileSizeBytes(o.path.c_str());
    if (sz >= 0) {
      o.bytes = sz;
      o.onDisk = true;
    }
    appendUnique(out, std::move(o));
  }
}

void markActive(std::vector<KernelOption> &opts) {
  const std::string activeId = KernelDownload::ActiveId();
  const int64_t activeSz = Utility::FileSizeBytes(KernelDownload::kActivePath);
  for (auto &o : opts) {
    if (!activeId.empty() && o.id == activeId) {
      o.isActive = true;
    } else if (o.path == KernelDownload::kActivePath || o.id == "active") {
      o.isActive = true;
    } else if (o.onDisk && activeSz > 0 && o.bytes == activeSz && o.path.find("bzImage-") != std::string::npos) {
      // same size as active — weak hint only when ids unknown
      if (activeId.empty()) {
        o.isActive = true;
      }
    }
  }
}

} // namespace

namespace KernelDownload {

std::string ActiveId() {
  std::string id = readFirstLine(kIdPath);
  if (id.empty()) {
    id = readFirstLine(kUserIdPath);
  }
  return id;
}

std::vector<KernelOption> ListOptions(SouthbridgeKind sb) {
  std::vector<KernelOption> out;
  for (int i = 0; i < KernelCatalog::Count(); i++) {
    const KernelCatalogEntry &e = KernelCatalog::Entry(i);
    if (!KernelCatalog::Compatible(e, sb)) {
      continue;
    }
    appendUnique(out, optionFromCatalog(e));
  }
  loadExtraCatalog(out, sb);
  scanDir(kBootDir, out);
  scanDir(kUserBootDir, out);

  {
    KernelOption active;
    active.id = "active";
    active.title = "Active bzImage";
    active.path = kActivePath;
    active.minBytes = kMinKernelBytes;
    active.maxBytes = kMaxKernelBytes;
    const int64_t sz = Utility::FileSizeBytes(kActivePath);
    if (sz >= 0) {
      active.bytes = sz;
      active.onDisk = true;
      char t[128];
      std::snprintf(t, sizeof(t), "Active bzImage (%lld B)", static_cast<long long>(sz));
      active.title = t;
    } else {
      active.title = "Active bzImage (missing)";
    }
    appendUnique(out, std::move(active));
  }

  // Enrich scanned/extra rows with catalog releasedYmd / recommended when ids match.
  for (auto &o : out) {
    if (const KernelCatalogEntry *ce = KernelCatalog::FindById(o.id.c_str())) {
      if (o.releasedYmd == 0) {
        o.releasedYmd = ce->releasedYmd;
      }
      if (!o.recommended) {
        o.recommended = ce->recommended;
      }
      if (o.title.find(" B)") != std::string::npos && ce->title != nullptr) {
        // Prefer curated title over "bzImage-… (N B)" when we know the id.
        o.title = ce->title;
      }
    }
  }

  // Newest first (releasedYmd desc) — manual swap sort (avoid libc++ std::sort size).
  for (size_t i = 0; i < out.size(); i++) {
    size_t best = i;
    for (size_t j = i + 1; j < out.size(); j++) {
      if (out[j].releasedYmd > out[best].releasedYmd) {
        best = j;
      } else if (out[j].releasedYmd == out[best].releasedYmd && out[j].recommended &&
                 !out[best].recommended) {
        best = j;
      }
    }
    if (best != i) {
      KernelOption tmp = out[i];
      out[i] = out[best];
      out[best] = tmp;
    }
  }

  markActive(out);
  return out;
}

bool Activate(const char *srcPath, const char *id) {
  if (srcPath == nullptr || srcPath[0] == '\0') {
    return false;
  }
  const int64_t sz = Utility::FileSizeBytes(srcPath);
  if (sz < kMinKernelBytes) {
    APP_LOG_WARN("KernelActivate: too small %lld", static_cast<long long>(sz));
    return false;
  }

  std::string err;
  if (std::strcmp(srcPath, kActivePath) != 0) {
    if (!copyFile(srcPath, kActivePath, err)) {
      APP_LOG_WARN("KernelActivate: copy to data failed: %s", err.c_str());
      return false;
    }
  }
  if (!copyFile(kActivePath, kUserActivePath, err)) {
    APP_LOG_WARN("KernelActivate: user mirror failed: %s", err.c_str());
  }

  const char *useId = (id && id[0]) ? id : "active";
  writeKernelId(kIdPath, useId);
  writeKernelId(kUserIdPath, useId);
  // Keep BootStackStatus path in sync if different constant.
  writeKernelId(BootStackStatus::kKernelIdPath, useId);
  APP_LOG_INFO("KernelActivate: id=%s src=%s bytes=%lld", useId, srcPath, static_cast<long long>(sz));
  return true;
}

KernelDownloadResult DownloadAndActivate(const KernelOption &opt) {
  KernelDownloadResult out;
  if (!opt.canDownload || opt.url.empty()) {
    out.error = "No download URL — Mac sync or add ps4-kernel-catalog.txt";
    return out;
  }

  const std::string dest = opt.path.empty() ? namedPathForId(opt.id.c_str()) : opt.path;
  APP_LOG_INFO("KernelDownload: %s -> %s (+ activate)", opt.id.c_str(), dest.c_str());
  Utility::EnsureParentDirFullPerms(kUserActivePath);

  const HttpsDownloadResult dl =
      HttpsDownload::ToFile(opt.url.c_str(), dest.c_str(), opt.minBytes, opt.maxBytes);
  if (!dl.ok) {
    out.error = dl.error;
    return out;
  }

  if (opt.expectedBytes > 0 && dl.bytesWritten != opt.expectedBytes) {
    APP_LOG_WARN("KernelDownload: size %lld B (expected %lld) — keeping",
                 static_cast<long long>(dl.bytesWritten), static_cast<long long>(opt.expectedBytes));
  }

  if (!Activate(dest.c_str(), opt.id.c_str())) {
    out.error = "Downloaded but failed to activate bzImage";
    return out;
  }

  out.ok = true;
  out.bytesWritten = dl.bytesWritten;
  APP_LOG_INFO("KernelDownload OK %lld bytes kernel=%s", static_cast<long long>(dl.bytesWritten),
               opt.id.c_str());
  return out;
}

KernelDownloadResult DownloadEntry(const KernelCatalogEntry &entry) {
  return DownloadAndActivate(optionFromCatalog(entry));
}

} // namespace KernelDownload
