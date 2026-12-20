/*
 * libLLVM-11.so.1 compatibility shim for the Mesa PS4 sidecar (/opt/mesa-ps4-patched).
 *
 * The sidecar libvulkan_radeon.so was built against a release LLVM 11 (SONAME libLLVM-11.so.1).
 * psxitarch ships llvm-libs-git 11.0.0_r355126 (SONAME libLLVM-11.so) — same LLVM_11 symbol
 * version, but 5 C++ symbols differ.  Without them the RADV ICD fails to dlopen, Wine gets a
 * Vulkan instance with no driver, and DXVK dies with "VK_KHR_surface not supported" →
 * WoW: "Your 3D accelerator card is not supported".
 *
 * This shim DT_NEEDs the system libLLVM-11.so (everything else resolves there) and defines the
 * missing 5.  They are only reachable on RADV's LLVM shader path; the launcher runs the sidecar
 * with ACO, so they should never execute — if they do, fail loudly instead of corrupting state.
 *
 * Build (on the PS4):
 *   gcc -O2 -shared -fPIC -o libLLVM-11.so.1 ps4-llvm11-shim.c \
 *     -Wl,-soname,libLLVM-11.so.1 -Wl,--version-script=<(echo 'LLVM_11 { global: *; };') \
 *     -Wl,--no-as-needed /usr/lib/libLLVM-11.so
 */
#include <stdio.h>
#include <stdlib.h>

/* llvm::raw_ostream colour hooks (virtual; referenced from vtables). Return *this. */
void *ps4_shim_resetColor(void *self) __asm__("_ZN4llvm11raw_ostream10resetColorEv");
void *ps4_shim_changeColor(void *self, int c, _Bool bold, _Bool bg)
    __asm__("_ZN4llvm11raw_ostream11changeColorENS0_6ColorsEbb");
void *ps4_shim_reverseColor(void *self) __asm__("_ZN4llvm11raw_ostream12reverseColorEv");

void *ps4_shim_resetColor(void *self) { return self; }
void *ps4_shim_changeColor(void *self, int c, _Bool bold, _Bool bg)
{
	(void)c; (void)bold; (void)bg;
	return self;
}
void *ps4_shim_reverseColor(void *self) { return self; }

/* Atomic instruction constructors — LLVM shader backend only (never with ACO). */
void ps4_shim_atomicrmw(void) __asm__(
    "_ZN4llvm13AtomicRMWInstC1ENS0_5BinOpEPNS_5ValueES3_NS_5AlignENS_14AtomicOrderingEhPNS_11InstructionE");
void ps4_shim_cmpxchg(void) __asm__(
    "_ZN4llvm17AtomicCmpXchgInstC1EPNS_5ValueES2_S2_NS_5AlignENS_14AtomicOrderingES4_hPNS_11InstructionE");

static void ps4_shim_die(const char *what)
{
	fprintf(stderr, "ps4-llvm11-shim: %s called — RADV LLVM path is unsupported with the "
	                "sidecar; run with ACO (unset PS4_WOW_LLVM)\n", what);
	abort();
}
void ps4_shim_atomicrmw(void) { ps4_shim_die("AtomicRMWInst ctor"); }
void ps4_shim_cmpxchg(void) { ps4_shim_die("AtomicCmpXchgInst ctor"); }
