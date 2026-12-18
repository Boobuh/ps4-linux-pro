#include "KernelDetect.h"

#include <cctype>
#include <cstdio>
#include <cstring>
#include <vector>

#include "KernelCatalog.h"
#include "LinuxBootStackCheck.h"
#include "Utility.h"

namespace {

static bool isIdentChar(unsigned char c) {
  return std::isalnum(c) != 0 || c == '.' || c == '-' || c == '_';
}

/// Extract first `N.N.N[-suffix]` UTS-like token from a printable window.
static std::string extractVersionToken(const char *s, size_t n) {
  for (size_t i = 0; i + 4 < n; i++) {
    if (!std::isdigit(static_cast<unsigned char>(s[i]))) {
      continue;
    }
    size_t j = i;
    int dots = 0;
    while (j < n && (std::isdigit(static_cast<unsigned char>(s[j])) || s[j] == '.')) {
      if (s[j] == '.') {
        dots++;
      }
      j++;
    }
    if (dots < 2) {
      continue;
    }
    // optional -localversion
    if (j < n && s[j] == '-') {
      size_t k = j + 1;
      while (k < n && isIdentChar(static_cast<unsigned char>(s[k])) && s[k] != ' ') {
        k++;
      }
      if (k > j + 1) {
        j = k;
      }
    }
    if (j > i + 4) {
      return std::string(s + i, s + j);
    }
  }
  return {};
}

static std::string trim(std::string s) {
  while (!s.empty() && (s.back() == '\n' || s.back() == '\r' || s.back() == ' ')) {
    s.pop_back();
  }
  size_t a = 0;
  while (a < s.size() && (s[a] == ' ' || s[a] == '\n' || s[a] == '\r')) {
    a++;
  }
  return s.substr(a);
}

static const KernelCatalogEntry *matchCatalog(const std::string &id, const std::string &version, int64_t bytes) {
  if (!id.empty()) {
    if (const KernelCatalogEntry *e = KernelCatalog::FindById(id.c_str())) {
      return e;
    }
  }
  for (int i = 0; i < KernelCatalog::Count(); i++) {
    const KernelCatalogEntry &e = KernelCatalog::Entry(i);
    if (e.expectedBytes > 0 && bytes == e.expectedBytes) {
      return &e;
    }
  }
  if (!version.empty()) {
    // Prefer specific uname tags (mts-cec > mts > stock neocine) over bare 5.4.247.
    static const char *kVersionHints[] = {
        "neocine-1.1-mts-cec", "neocine-1.1-mts", "neocine-1.1", "5.4.170",
    };
    for (const char *hint : kVersionHints) {
      if (version.find(hint) == std::string::npos) {
        continue;
      }
      for (int i = 0; i < KernelCatalog::Count(); i++) {
        const KernelCatalogEntry &e = KernelCatalog::Entry(i);
        if (std::strstr(e.id, hint) != nullptr || (std::strcmp(hint, "neocine-1.1") == 0 &&
                                                   std::strcmp(e.id, "feernt-5.4.247-neocine") == 0)) {
          return &e;
        }
      }
    }
  }
  return nullptr;
}

static std::string shortNameFromTitle(const char *title) {
  if (title == nullptr || title[0] == '\0') {
    return {};
  }
  // "feeRnt 5.4.247 neocine (Baikal Pro)" → "feeRnt neocine"
  std::string t(title);
  // drop parenthetical
  const auto paren = t.find(" (");
  if (paren != std::string::npos) {
    t = t.substr(0, paren);
  }
  // drop bare version tokens like 5.4.247
  std::string out;
  size_t i = 0;
  while (i < t.size()) {
    while (i < t.size() && t[i] == ' ') {
      i++;
    }
    size_t j = i;
    while (j < t.size() && t[j] != ' ') {
      j++;
    }
    std::string tok = t.substr(i, j - i);
    i = j;
    if (tok.empty()) {
      continue;
    }
    if (std::isdigit(static_cast<unsigned char>(tok[0])) && tok.find('.') != std::string::npos) {
      continue;
    }
    if (!out.empty()) {
      out += ' ';
    }
    out += tok;
  }
  return out.empty() ? std::string(title) : out;
}

} // namespace

std::string DetectedKernel::MenuLabel() const {
  if (!present) {
    return "missing";
  }
  if (!name.empty() && !version.empty()) {
    return name + " " + version;
  }
  if (!version.empty()) {
    return version;
  }
  if (!title.empty()) {
    return title;
  }
  if (!id.empty()) {
    return id;
  }
  if (bytes > 0) {
    char buf[48];
    std::snprintf(buf, sizeof(buf), "bzImage %lld B", static_cast<long long>(bytes));
    return buf;
  }
  return "unknown";
}

std::string KernelDetect::ScanVersionInFile(const char *path) {
  if (path == nullptr) {
    return {};
  }
  FILE *f = std::fopen(path, "rb");
  if (f == nullptr) {
    return {};
  }

  constexpr size_t kChunk = 64 * 1024;
  constexpr size_t kOverlap = 256;
  std::vector<unsigned char> buf(kChunk + kOverlap);
  size_t carry = 0;
  std::string best;

  while (true) {
    const size_t nread = std::fread(buf.data() + carry, 1, kChunk, f);
    const size_t total = carry + nread;
    if (total == 0) {
      break;
    }

    // Build printable runs and look for version tokens / known tags
    std::string run;
    auto flush = [&]() {
      if (run.size() < 8) {
        run.clear();
        return;
      }
      const bool interesting = run.find("neocine") != std::string::npos || run.find("SMP") != std::string::npos ||
                               run.find("Linux") != std::string::npos || run.find("ps4") != std::string::npos ||
                               run.find("5.4.") != std::string::npos || run.find("6.") != std::string::npos;
      if (!interesting) {
        run.clear();
        return;
      }
      std::string ver = extractVersionToken(run.c_str(), run.size());
      if (ver.size() >= 5) {
        // Prefer longer / more specific (with localversion)
        if (ver.size() > best.size() || (ver.size() == best.size() && ver.find('-') != std::string::npos &&
                                         best.find('-') == std::string::npos)) {
          best = ver;
        }
      }
      run.clear();
    };

    for (size_t i = 0; i < total; i++) {
      const unsigned char c = buf[i];
      if (c >= 32 && c < 127) {
        run.push_back(static_cast<char>(c));
        if (run.size() > 240) {
          flush();
        }
      } else {
        flush();
      }
    }
    flush();

    if (nread < kChunk) {
      break;
    }
    // keep overlap
    if (total >= kOverlap) {
      std::memmove(buf.data(), buf.data() + total - kOverlap, kOverlap);
      carry = kOverlap;
    } else {
      carry = 0;
    }
  }

  std::fclose(f);
  return best;
}

DetectedKernel KernelDetect::Detect(const char *bzImagePath, const char *kernelIdPath) {
  DetectedKernel d;
  const char *bz = bzImagePath != nullptr ? bzImagePath : BootStackStatus::kBzImagePath;
  const char *idPath = kernelIdPath != nullptr ? kernelIdPath : BootStackStatus::kKernelIdPath;

  d.bytes = Utility::FileSizeBytes(bz);
  d.present = d.bytes > 0;
  if (!d.present) {
    return d;
  }

  std::string idRaw;
  if (Utility::ReadTextFile(idPath, idRaw)) {
    d.id = trim(idRaw);
  }

  d.version = ScanVersionInFile(bz);

  const KernelCatalogEntry *cat = matchCatalog(d.id, d.version, d.bytes);
  if (cat != nullptr) {
    d.id = cat->id;
    d.title = cat->title;
    d.name = shortNameFromTitle(cat->title);
    // If scan failed, synthesize version from id / title
    if (d.version.empty()) {
      // feernt-5.4.247-neocine → try scan title for 5.4.247
      d.version = extractVersionToken(cat->title, std::strlen(cat->title));
      if (d.version.empty()) {
        // pull from id after first digit
        const char *p = cat->id;
        while (*p && !std::isdigit(static_cast<unsigned char>(*p))) {
          p++;
        }
        if (*p) {
          d.version = extractVersionToken(p, std::strlen(p));
        }
      }
    }
  } else if (!d.version.empty()) {
    d.name = "Linux";
  } else {
    d.name = "bzImage";
  }

  // Persist id when resolved and file missing/stale (avoid rewrite every refresh)
  if (cat != nullptr && !d.id.empty()) {
    std::string existing;
    bool same = false;
    if (Utility::ReadTextFile(idPath, existing)) {
      same = (trim(existing) == d.id);
    }
    if (!same) {
      FILE *meta = std::fopen(idPath, "w");
      if (meta != nullptr) {
        std::fprintf(meta, "%s\n", d.id.c_str());
        std::fclose(meta);
      }
    }
  }

  return d;
}
