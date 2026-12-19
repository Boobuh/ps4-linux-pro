#include "InitramfsSelect.h"

#include <dirent.h>

#include <cerrno>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "AppFileLog.h"
#include "HttpsDownload.h"
#include "KernelCatalog.h"
#include "Utility.h"

namespace {

static constexpr int64_t kMinInitBytes = 3'000'000;
static constexpr int64_t kMaxInitBytes = 25'000'000;

// Built-in catalog. URLs empty until Mac sync / release hosts assets — local detect still works.
static const InitramfsCatalogEntry kBuiltIn[] = {
    {
        "baikal-multislot",
        "Baikal multi-slot (prepare/sync)",
        "",
        "initramfs-baikal-multislot.cpio.gz",
        0,
        kMinInitBytes,
        kMaxInitBytes,
        kKernelSbBaikal,
        "neocine-1.1-mts-cec,neocine-1.1-mts,feernt-5.4.247-neocine,feernt-5.4.247-baikal-mt76,feernt-5.4.247-baikal-dfaus",
        true,
    },
    {
        "aeolia-belize",
        "Aeolia/Belize (prepare/sync)",
        "",
        "initramfs-aeolia-belize.cpio.gz",
        0,
        kMinInitBytes,
        kMaxInitBytes,
        kKernelSbAeoliaBelize,
        "feernt-6.15.4-crashnt-4.8.3,feernt-5.15.15-obsidianx-4.0",
        true,
    },
    {
        "known-good",
        "Last-known-good snapshot",
        "",
        "initramfs.cpio.gz.known-good",
        0,
        kMinInitBytes,
        kMaxInitBytes,
        kKernelSbAll,
        "",
        false,
    },
};

bool idInList(const char *list, const char *id) {
  if (list == nullptr || list[0] == '\0') {
    return true; // empty = any
  }
  if (id == nullptr || id[0] == '\0') {
    return true;
  }
  const std::string hay(list);
  const std::string needle(id);
  size_t start = 0;
  while (start < hay.size()) {
    size_t comma = hay.find(',', start);
    if (comma == std::string::npos) {
      comma = hay.size();
    }
    std::string tok = hay.substr(start, comma - start);
    while (!tok.empty() && (tok.front() == ' ' || tok.front() == '\t')) {
      tok.erase(tok.begin());
    }
    while (!tok.empty() && (tok.back() == ' ' || tok.back() == '\t')) {
      tok.pop_back();
    }
    if (tok == needle) {
      return true;
    }
    start = comma + 1;
  }
  return false;
}

std::string joinBoot(const char *dir, const char *name) {
  return std::string(dir) + "/" + name;
}

bool copyFile(const char *src, const char *dst) {
  FILE *in = std::fopen(src, "rb");
  if (!in) {
    return false;
  }
  const std::string part = std::string(dst) + ".part";
  Utility::EnsureParentDirFullPerms(dst);
  FILE *out = std::fopen(part.c_str(), "wb");
  if (!out) {
    std::fclose(in);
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
      return false;
    }
  }
  std::fclose(in);
  std::fclose(out);
  std::remove(dst);
  return std::rename(part.c_str(), dst) == 0;
}

void writeText(const char *path, const char *body) {
  Utility::EnsureParentDirFullPerms(path);
  Utility::WriteTextFile(path, std::string(body) + "\n");
}

std::string readFirstLine(const char *path) {
  std::string raw;
  if (!Utility::ReadTextFile(path, raw) || raw.empty()) {
    return {};
  }
  const size_t nl = raw.find('\n');
  std::string line = nl == std::string::npos ? raw : raw.substr(0, nl);
  while (!line.empty() && (line.back() == '\r' || line.back() == ' ')) {
    line.pop_back();
  }
  return line;
}

bool looksLikeInitramfsName(const char *name) {
  if (name == nullptr) {
    return false;
  }
  // initramfs.cpio.gz, initramfs-*.cpio.gz, *.cpio.gz.known-good
  if (std::strncmp(name, "initramfs", 9) != 0) {
    return false;
  }
  return std::strstr(name, ".cpio.gz") != nullptr;
}

std::string idFromFileName(const char *name) {
  if (name == nullptr) {
    return {};
  }
  if (std::strcmp(name, "initramfs.cpio.gz") == 0) {
    return "active";
  }
  if (std::strcmp(name, "initramfs.cpio.gz.known-good") == 0) {
    return "known-good";
  }
  // initramfs-FOO.cpio.gz → FOO
  const char *start = name;
  if (std::strncmp(name, "initramfs-", 10) == 0) {
    start = name + 10;
  } else if (std::strncmp(name, "initramfs.", 10) == 0) {
    start = name + 10;
  }
  std::string s(start);
  const size_t dot = s.find(".cpio.gz");
  if (dot != std::string::npos) {
    s.resize(dot);
  }
  return s.empty() ? std::string(name) : s;
}

InitramfsOption optionFromCatalog(const InitramfsCatalogEntry &e) {
  InitramfsOption o;
  o.id = e.id ? e.id : "";
  o.title = e.title ? e.title : o.id;
  o.path = joinBoot(InitramfsSelect::kBootDir, e.fileName ? e.fileName : "initramfs.cpio.gz");
  o.url = e.url ? e.url : "";
  o.minBytes = e.minBytes;
  o.maxBytes = e.maxBytes;
  o.expectedBytes = e.expectedBytes;
  o.recommended = e.recommended;
  o.canDownload = e.url != nullptr && e.url[0] != '\0';
  const int64_t sz = Utility::FileSizeBytes(o.path.c_str());
  if (sz >= 0) {
    o.bytes = sz;
    o.onDisk = true;
  }
  // Also accept file only on user slot.
  if (!o.onDisk) {
    const std::string userPath = joinBoot(InitramfsSelect::kUserBootDir, e.fileName ? e.fileName : "");
    const int64_t usz = Utility::FileSizeBytes(userPath.c_str());
    if (usz >= 0) {
      o.path = userPath;
      o.bytes = usz;
      o.onDisk = true;
    }
  }
  return o;
}

void appendUnique(std::vector<InitramfsOption> &out, InitramfsOption &&opt) {
  for (const auto &e : out) {
    if (e.id == opt.id || e.path == opt.path) {
      return;
    }
  }
  out.push_back(std::move(opt));
}

void scanDir(const char *dir, std::vector<InitramfsOption> &out) {
  DIR *d = opendir(dir);
  if (!d) {
    return;
  }
  struct dirent *ent = nullptr;
  while ((ent = readdir(d)) != nullptr) {
    if (!looksLikeInitramfsName(ent->d_name)) {
      continue;
    }
    const std::string path = joinBoot(dir, ent->d_name);
    const int64_t sz = Utility::FileSizeBytes(path.c_str());
    if (sz < 0) {
      continue;
    }
    InitramfsOption o;
    o.id = idFromFileName(ent->d_name);
    o.path = path;
    o.bytes = sz;
    o.onDisk = true;
    o.minBytes = kMinInitBytes;
    o.maxBytes = kMaxInitBytes;
    char title[160];
    std::snprintf(title, sizeof(title), "%s (%lld B)", ent->d_name, static_cast<long long>(sz));
    o.title = title;
    appendUnique(out, std::move(o));
  }
  closedir(d);
}

void loadExtraCatalog(std::vector<InitramfsOption> &out, SouthbridgeKind sb, const char *kernelId) {
  std::string raw;
  if (!Utility::ReadTextFile(InitramfsSelect::kExtraCatalogPath, raw) || raw.empty()) {
    const std::string userCat =
        std::string(InitramfsSelect::kUserBootDir) + "/ps4-initramfs-catalog.txt";
    if (!Utility::ReadTextFile(userCat.c_str(), raw) || raw.empty()) {
      return;
    }
  }
  // Lines: id|title|url|filename|min|max|kernels|sb_mask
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
    std::string fields[8];
    size_t f = 0, start = 0;
    for (; f < 8; f++) {
      size_t bar = line.find('|', start);
      if (bar == std::string::npos) {
        fields[f] = line.substr(start);
        f++;
        break;
      }
      fields[f] = line.substr(start, bar - start);
      start = bar + 1;
    }
    if (fields[0].empty() || fields[3].empty()) {
      continue;
    }
    if (!fields[6].empty() && kernelId && kernelId[0] && !idInList(fields[6].c_str(), kernelId)) {
      continue;
    }
    if (!fields[7].empty()) {
      const unsigned mask = static_cast<unsigned>(std::strtoul(fields[7].c_str(), nullptr, 0));
      if (sb != SouthbridgeKind::Unknown && mask != 0 &&
          (mask & KernelCatalog::MaskForSouthbridge(sb)) == 0) {
        continue;
      }
    }
    InitramfsOption o;
    o.id = fields[0];
    o.title = fields[1].empty() ? fields[0] : fields[1];
    o.url = fields[2];
    o.path = joinBoot(InitramfsSelect::kBootDir, fields[3].c_str());
    o.minBytes = fields[4].empty() ? kMinInitBytes : std::atoll(fields[4].c_str());
    o.maxBytes = fields[5].empty() ? kMaxInitBytes : std::atoll(fields[5].c_str());
    o.canDownload = !o.url.empty();
    const int64_t sz = Utility::FileSizeBytes(o.path.c_str());
    if (sz >= 0) {
      o.bytes = sz;
      o.onDisk = true;
    }
    appendUnique(out, std::move(o));
  }
}

void markActive(std::vector<InitramfsOption> &opts) {
  const int64_t activeSz = Utility::FileSizeBytes(InitramfsSelect::kActivePath);
  const std::string activeId = InitramfsSelect::ActiveId();
  for (auto &o : opts) {
    if (!activeId.empty() && o.id == activeId) {
      o.isActive = true;
    } else if (o.path == InitramfsSelect::kActivePath ||
               (o.onDisk && activeSz > 0 && o.bytes == activeSz && o.path.find("initramfs.cpio.gz") != std::string::npos &&
                o.path.find("known-good") == std::string::npos && o.id == "active")) {
      o.isActive = true;
    }
  }
}

} // namespace

namespace InitramfsCatalog {

int Count() { return static_cast<int>(sizeof(kBuiltIn) / sizeof(kBuiltIn[0])); }

const InitramfsCatalogEntry &Entry(int index) {
  if (index < 0 || index >= Count()) {
    return kBuiltIn[0];
  }
  return kBuiltIn[index];
}

bool CompatibleWithKernel(const InitramfsCatalogEntry &e, const char *kernelId) {
  return idInList(e.kernelIds, kernelId);
}

bool CompatibleWithSouthbridge(const InitramfsCatalogEntry &e, SouthbridgeKind kind) {
  if (kind == SouthbridgeKind::Unknown) {
    return true;
  }
  return (e.southbridges & KernelCatalog::MaskForSouthbridge(kind)) != 0;
}

} // namespace InitramfsCatalog

namespace InitramfsSelect {

std::string ActiveId() {
  std::string id = readFirstLine(kIdPath);
  if (id.empty()) {
    id = readFirstLine(kUserIdPath);
  }
  return id;
}

std::string MappedIdForKernel(const char *kernelId) {
  if (kernelId == nullptr || kernelId[0] == '\0') {
    return {};
  }
  std::string raw;
  if (!Utility::ReadTextFile(kMapPath, raw)) {
    return {};
  }
  const std::string key = std::string(kernelId) + "=";
  const size_t pos = raw.find(key);
  if (pos == std::string::npos) {
    return {};
  }
  size_t start = pos + key.size();
  size_t end = raw.find('\n', start);
  if (end == std::string::npos) {
    end = raw.size();
  }
  std::string val = raw.substr(start, end - start);
  while (!val.empty() && (val.back() == '\r' || val.back() == ' ')) {
    val.pop_back();
  }
  return val;
}

bool SetMappedIdForKernel(const char *kernelId, const char *initramfsId) {
  if (kernelId == nullptr || kernelId[0] == '\0' || initramfsId == nullptr) {
    return false;
  }
  std::string raw;
  (void)Utility::ReadTextFile(kMapPath, raw);
  const std::string key = std::string(kernelId) + "=";
  std::string out;
  size_t pos = 0;
  bool replaced = false;
  while (pos < raw.size()) {
    size_t end = raw.find('\n', pos);
    if (end == std::string::npos) {
      end = raw.size();
    }
    std::string line = raw.substr(pos, end - pos);
    pos = end + 1;
    if (line.compare(0, key.size(), key) == 0) {
      out += key;
      out += initramfsId;
      out += '\n';
      replaced = true;
    } else if (!line.empty()) {
      out += line;
      out += '\n';
    }
  }
  if (!replaced) {
    out += key;
    out += initramfsId;
    out += '\n';
  }
  return Utility::WriteTextFile(kMapPath, out);
}

std::vector<InitramfsOption> ListOptions(SouthbridgeKind sb, const char *kernelId) {
  std::vector<InitramfsOption> preferred;
  std::vector<InitramfsOption> other;

  for (int i = 0; i < InitramfsCatalog::Count(); i++) {
    const InitramfsCatalogEntry &e = InitramfsCatalog::Entry(i);
    if (!InitramfsCatalog::CompatibleWithSouthbridge(e, sb)) {
      continue;
    }
    InitramfsOption o = optionFromCatalog(e);
    const bool kernOk = InitramfsCatalog::CompatibleWithKernel(e, kernelId);
    if (kernOk) {
      appendUnique(preferred, std::move(o));
    } else {
      appendUnique(other, std::move(o));
    }
  }

  loadExtraCatalog(preferred, sb, kernelId);
  scanDir(kBootDir, preferred);
  scanDir(kUserBootDir, preferred);

  // Always surface the live active file.
  {
    InitramfsOption active;
    active.id = "active";
    active.title = "Active initramfs.cpio.gz";
    active.path = kActivePath;
    active.minBytes = kMinInitBytes;
    active.maxBytes = kMaxInitBytes;
    const int64_t sz = Utility::FileSizeBytes(kActivePath);
    if (sz >= 0) {
      active.bytes = sz;
      active.onDisk = true;
      char t[128];
      std::snprintf(t, sizeof(t), "Active initramfs.cpio.gz (%lld B)", static_cast<long long>(sz));
      active.title = t;
    } else {
      active.title = "Active initramfs.cpio.gz (missing)";
    }
    appendUnique(preferred, std::move(active));
  }

  for (auto &o : other) {
    appendUnique(preferred, std::move(o));
  }

  // Prefer mapped id for current kernel at top.
  const std::string mapped = MappedIdForKernel(kernelId);
  if (!mapped.empty()) {
    for (size_t i = 0; i < preferred.size(); i++) {
      if (preferred[i].id == mapped) {
        preferred[i].recommended = true;
        if (i > 0) {
          InitramfsOption tmp = preferred[i];
          preferred.erase(preferred.begin() + static_cast<std::ptrdiff_t>(i));
          preferred.insert(preferred.begin(), std::move(tmp));
        }
        break;
      }
    }
  }

  markActive(preferred);
  return preferred;
}

bool Activate(const char *srcPath, const char *id, const char *kernelIdForMap) {
  if (srcPath == nullptr || srcPath[0] == '\0') {
    return false;
  }
  const int64_t sz = Utility::FileSizeBytes(srcPath);
  if (sz < kMinInitBytes) {
    APP_LOG_WARN("InitramfsActivate: too small %lld", static_cast<long long>(sz));
    return false;
  }

  // If already the active path, still refresh mirrors/id.
  if (std::strcmp(srcPath, kActivePath) != 0) {
    if (!copyFile(srcPath, kActivePath)) {
      APP_LOG_WARN("InitramfsActivate: copy to data failed");
      return false;
    }
  }
  if (!copyFile(kActivePath, kUserActivePath)) {
    // Title sandbox often cannot write /user/system/boot. /data stays the boot SoT.
    const int mirrorErr = errno;
    const int64_t userBytes = Utility::FileSizeBytes(kUserActivePath);
    APP_LOG_WARN("InitramfsActivate: user mirror failed errno=%d userBytes=%lld", mirrorErr,
                 static_cast<long long>(userBytes));
  }
  // Refresh LKG alongside (safe snapshot).
  const std::string lkgData = joinBoot(kBootDir, "initramfs.cpio.gz.known-good");
  const std::string lkgUser = joinBoot(kUserBootDir, "initramfs.cpio.gz.known-good");
  (void)copyFile(kActivePath, lkgData.c_str());
  (void)copyFile(kActivePath, lkgUser.c_str());

  const char *useId = (id && id[0]) ? id : "active";
  writeText(kIdPath, useId);
  writeText(kUserIdPath, useId);
  if (kernelIdForMap && kernelIdForMap[0]) {
    SetMappedIdForKernel(kernelIdForMap, useId);
  }
  APP_LOG_INFO("InitramfsActivate: id=%s src=%s bytes=%lld", useId, srcPath, static_cast<long long>(sz));
  return true;
}

DownloadResult DownloadAndActivate(const InitramfsOption &opt, const char *kernelIdForMap) {
  DownloadResult out;
  if (!opt.canDownload || opt.url.empty()) {
    out.error = "No download URL — Mac sync or add ps4-initramfs-catalog.txt";
    return out;
  }
  const HttpsDownloadResult dl =
      HttpsDownload::ToFile(opt.url.c_str(), opt.path.c_str(), opt.minBytes, opt.maxBytes);
  if (!dl.ok) {
    out.error = dl.error;
    return out;
  }
  out.bytesWritten = dl.bytesWritten;
  if (!Activate(opt.path.c_str(), opt.id.c_str(), kernelIdForMap)) {
    out.error = "Downloaded but failed to activate";
    return out;
  }
  out.ok = true;
  return out;
}

namespace {

bool fileReadable(const char *path) {
  FILE *f = std::fopen(path, "rb");
  if (!f) {
    return false;
  }
  std::fclose(f);
  return true;
}

bool gzipMagicOk(const char *path) {
  FILE *f = std::fopen(path, "rb");
  unsigned char mag[2] = {0, 0};
  const size_t n = f ? std::fread(mag, 1, 2, f) : 0;
  if (f) {
    std::fclose(f);
  }
  return n == 2 && mag[0] == 0x1f && mag[1] == 0x8b;
}

bool filesEqual(const char *a, const char *b) {
  FILE *fa = std::fopen(a, "rb");
  FILE *fb = std::fopen(b, "rb");
  if (!fa || !fb) {
    if (fa) {
      std::fclose(fa);
    }
    if (fb) {
      std::fclose(fb);
    }
    return false;
  }
  unsigned char ba[8192];
  unsigned char bb[8192];
  bool ok = true;
  for (;;) {
    const size_t na = std::fread(ba, 1, sizeof(ba), fa);
    const size_t nb = std::fread(bb, 1, sizeof(bb), fb);
    if (na != nb || (na && std::memcmp(ba, bb, na) != 0)) {
      ok = false;
      break;
    }
    if (!na) {
      break;
    }
  }
  std::fclose(fa);
  std::fclose(fb);
  return ok;
}

void writeStampBoth(const char *name, const char *value) {
  std::string body = std::string(value) + "\n";
  (void)Utility::WriteTextFile(std::string(kBootDir) + "/" + name, body);
  (void)Utility::WriteTextFile(std::string(kUserBootDir) + "/" + name, body);
}

bool stampIs(const char *name, const char *want) {
  return readFirstLine((std::string(kBootDir) + "/" + name).c_str()) == want;
}

const InitramfsCatalogEntry *catalogById(const char *id) {
  if (id == nullptr || id[0] == '\0') {
    return nullptr;
  }
  for (int i = 0; i < InitramfsCatalog::Count(); i++) {
    const InitramfsCatalogEntry &e = InitramfsCatalog::Entry(i);
    if (e.id && std::strcmp(e.id, id) == 0) {
      return &e;
    }
  }
  return nullptr;
}

bool idCompatible(const char *id, SouthbridgeKind sb, const char *kernelId) {
  const InitramfsCatalogEntry *e = catalogById(id);
  if (!e) {
    // Unknown local file: still allow if kernel id empty; otherwise require catalog match.
    return kernelId == nullptr || kernelId[0] == '\0';
  }
  if (!InitramfsCatalog::CompatibleWithSouthbridge(*e, sb)) {
    return false;
  }
  return InitramfsCatalog::CompatibleWithKernel(*e, kernelId);
}

std::string pathForId(const std::string &id) {
  for (int i = 0; i < InitramfsCatalog::Count(); i++) {
    const InitramfsCatalogEntry &e = InitramfsCatalog::Entry(i);
    if (e.id && id == e.id) {
      InitramfsOption o = optionFromCatalog(e);
      if (o.onDisk) {
        return o.path;
      }
    }
  }
  const std::string named = joinBoot(InitramfsSelect::kBootDir, (std::string("initramfs-") + id + ".cpio.gz").c_str());
  if (Utility::FileSizeBytes(named.c_str()) >= kMinInitBytes) {
    return named;
  }
  return {};
}

} // namespace

std::string RequiredIdFor(SouthbridgeKind sb, const char *kernelId) {
  const std::string mapped = MappedIdForKernel(kernelId);
  if (!mapped.empty() && idCompatible(mapped.c_str(), sb, kernelId)) {
    return mapped;
  }
  const char *best = nullptr;
  for (int i = 0; i < InitramfsCatalog::Count(); i++) {
    const InitramfsCatalogEntry &e = InitramfsCatalog::Entry(i);
    if (!InitramfsCatalog::CompatibleWithSouthbridge(e, sb)) {
      continue;
    }
    if (!InitramfsCatalog::CompatibleWithKernel(e, kernelId)) {
      continue;
    }
    if (e.recommended) {
      return e.id ? e.id : "";
    }
    if (best == nullptr) {
      best = e.id;
    }
  }
  return best ? best : "";
}

SovereigntyReport VerifyActive(SouthbridgeKind sb, const char *kernelId) {
  SovereigntyReport r;
  r.requiredId = RequiredIdFor(sb, kernelId);
  r.activeId = ActiveId();
  r.bytes = Utility::FileSizeBytes(kActivePath);
  if (r.bytes < kMinInitBytes || !gzipMagicOk(kActivePath)) {
    r.reason = "initramfs missing/not gzip";
    return r;
  }
  if (!r.requiredId.empty() &&
      (r.activeId != r.requiredId || !idCompatible(r.requiredId.c_str(), sb, kernelId))) {
    r.reason = "initramfs id != selection";
    return r;
  }
  // Compare the HDD mirror only when this title can open it. GoldHEN FTP can
  // read /user/system/boot even when the app sandbox cannot; an unreadable
  // mirror is not a byte mismatch. /data + named variant remain mandatory.
  if (fileReadable(kUserActivePath) && !filesEqual(kActivePath, kUserActivePath)) {
    r.reason = "initramfs slots differ";
    return r;
  }
  if (!fileReadable(kUserActivePath)) {
    APP_LOG_WARN("InitramfsVerify: /user slot not readable by title — /data is SoT");
  }
  const std::string named = pathForId(r.requiredId);
  if (!named.empty() && !filesEqual(kActivePath, named.c_str())) {
    r.reason = "initramfs bytes != variant";
    return r;
  }
  r.ok = true;
  r.reason = "sovereign";
  return r;
}

bool EnsureForSelection(SouthbridgeKind sb, const char *kernelId, const char *displayTok,
                                         const char *distroTok, SovereigntyReport *out) {
  SovereigntyReport r;
  r.requiredId = RequiredIdFor(sb, kernelId);
  if (r.requiredId.empty()) {
    r.reason = "no initramfs for selection";
    if (out) {
      *out = r;
    }
    return false;
  }
  if (displayTok && displayTok[0]) {
    writeStampBoth("ps4-boot-display.txt", displayTok);
  }
  if (distroTok && distroTok[0]) {
    writeStampBoth("ps4-linux-distro.txt", distroTok);
  }
  const std::string src = pathForId(r.requiredId);
  if (src.empty() && ActiveId() != r.requiredId) {
    r.reason = "matching initramfs not on disk";
    if (out) {
      *out = r;
    }
    return false;
  }
  const bool userReadable = fileReadable(kUserActivePath);
  const bool userMismatch = userReadable && !filesEqual(kActivePath, kUserActivePath);
  if (!src.empty() && (ActiveId() != r.requiredId || !filesEqual(kActivePath, src.c_str()) || userMismatch)) {
    APP_LOG_INFO("InitramfsEnsure: build id=%s", r.requiredId.c_str());
    if (!Activate(src.c_str(), r.requiredId.c_str(), kernelId)) {
      r.reason = "could not build initramfs";
      if (out) {
        *out = r;
      }
      return false;
    }
  }
  r = VerifyActive(sb, kernelId);
  if (r.ok && displayTok && displayTok[0] && !stampIs("ps4-boot-display.txt", displayTok)) {
    r.ok = false;
    r.reason = "display stamp != selection";
  }
  if (r.ok && distroTok && distroTok[0] && !stampIs("ps4-linux-distro.txt", distroTok)) {
    r.ok = false;
    r.reason = "distro stamp != selection";
  }
  if (r.ok) {
    char stamp[384];
    std::snprintf(stamp, sizeof(stamp), "verified=1\nid=%s\nkernel=%s\ndisplay=%s\ndistro=%s\nbytes=%lld\n",
                  r.requiredId.c_str(), kernelId ? kernelId : "", displayTok ? displayTok : "",
                  distroTok ? distroTok : "", static_cast<long long>(r.bytes));
    (void)Utility::WriteTextFile(kSovereignPath, stamp);
    (void)Utility::WriteTextFile("/user/system/boot/ps4-initramfs-sovereign.txt", stamp);
    APP_LOG_INFO("InitramfsEnsure: sovereign id=%s bytes=%lld", r.requiredId.c_str(),
                 static_cast<long long>(r.bytes));
  }
  if (out) {
    *out = r;
  }
  return r.ok;
}

} // namespace InitramfsSelect
