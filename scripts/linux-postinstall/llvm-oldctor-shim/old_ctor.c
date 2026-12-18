/* Provide two LLVM_11 symbols mesa-git dri still references after llvm11-libs
 * overwrote libLLVM with Align-taking Atomic* ctors (Xorg AIGLX → no GLX).
 * Build: gcc -shared -fPIC -O2 -o libllvm_oldctor.so old_ctor.c \
 *   -Wl,--version-script=vers.map \
 *   -Wl,-defsym,_ZN4llvm17AtomicCmpXchgInstC1…=llvm_old_atomic_cmpxchg_c1 \
 *   -Wl,-defsym,_ZN4llvm13AtomicRMWInstC1…=llvm_old_atomic_rmw_c1 -ldl
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdint.h>
#include <stdlib.h>

struct Align { uint64_t value; };

typedef void (*cmpx_t)(void *self, void *a, void *b, void *c,
                       struct Align al, unsigned o1, unsigned o2,
                       unsigned char is_vol, void *ins);
typedef void (*rmw_t)(void *self, unsigned binop, void *ptr, void *val,
                      struct Align al, unsigned ordering, unsigned char is_vol,
                      void *ins);

void llvm_old_atomic_cmpxchg_c1(
    void *self, void *a, void *b, void *c,
    unsigned o1, unsigned o2, unsigned char is_vol, void *ins)
{
  static cmpx_t p;
  if (!p) {
    p = (cmpx_t)dlsym(RTLD_DEFAULT,
        "_ZN4llvm17AtomicCmpXchgInstC1EPNS_5ValueES2_S2_NS_5AlignENS_"
        "14AtomicOrderingES4_hPNS_11InstructionE");
    if (!p)
      abort();
  }
  struct Align al = {1};
  p(self, a, b, c, al, o1, o2, is_vol, ins);
}

void llvm_old_atomic_rmw_c1(
    void *self, unsigned binop, void *ptr, void *val,
    unsigned ordering, unsigned char is_vol, void *ins)
{
  static rmw_t p;
  if (!p) {
    p = (rmw_t)dlsym(RTLD_DEFAULT,
        "_ZN4llvm13AtomicRMWInstC1ENS0_5BinOpEPNS_5ValueES3_NS_5AlignENS_"
        "14AtomicOrderingEhPNS_11InstructionE");
    if (!p)
      abort();
  }
  struct Align al = {1};
  p(self, binop, ptr, val, al, ordering, is_vol, ins);
}
