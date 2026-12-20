#!/usr/bin/env python3
"""Apply PS4 Gladius sidecar patches to Mesa 21.1.x source.

Never touches a live /usr Mesa tree. Run against an unpacked Mesa source dir
before meson. Idempotent.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

MARKER_IDS = "/* PS4_LINUX_PRO: Liverpool/Gladius IDs */"
MARKER_ACO = "/* PS4_LINUX_PRO: GFX7 MUBUF-addr64 (no FLAT) */"
MARKER_IB = "/* PS4_LINUX_PRO: no compute IB chain */"
MARKER_LLVM = "/* PS4_LINUX_PRO: LLVM no FLAT-for-global on GFX7 */"
MARKER_VIDEO = "/* PS4_LINUX_PRO: video caps skipped — old libdrm */"


def die(msg: str) -> None:
    raise SystemExit(msg)


def read(path: Path) -> str:
    if not path.is_file():
        die(f"missing {path}")
    return path.read_text()


def write(path: Path, text: str) -> None:
    path.write_text(text)


def replace_once(text: str, old: str, new: str, label: str) -> str:
    if old not in text:
        die(f"{label}: pattern missing")
    return text.replace(old, new, 1)


def patch_pci_ids(root: Path) -> None:
    path = root / "include/pci_ids/radeonsi_pci_ids.h"
    text = read(path)
    if "CHIPSET(0x9924, GLADIUS)" in text:
        print("pci ids already have Gladius")
        return
    old = "CHIPSET(0x665F, BONAIRE)\n"
    new = (
        "CHIPSET(0x665F, BONAIRE)\n"
        "\n"
        f"{MARKER_IDS}\n"
        "CHIPSET(0x9920, LIVERPOOL)\n"
        "CHIPSET(0x9922, LIVERPOOL)\n"
        "CHIPSET(0x9923, LIVERPOOL)\n"
        "CHIPSET(0x9924, GLADIUS)\n"
    )
    write(path, replace_once(text, old, new, "pci ids"))
    print("patched radeonsi_pci_ids.h (Liverpool/Gladius)")


def patch_amd_family(root: Path) -> None:
    path = root / "src/amd/common/amd_family.h"
    text = read(path)
    if "CHIP_GLADIUS" in text:
        print("amd_family.h already has CHIP_GLADIUS")
        return
    old = "   CHIP_BONAIRE, /* GFX7 (Sea Islands) */\n"
    new = (
        "   CHIP_BONAIRE, /* GFX7 (Sea Islands) */\n"
        "   CHIP_LIVERPOOL,\n"
        "   CHIP_GLADIUS,\n"
    )
    write(path, replace_once(text, old, new, "amd_family.h"))
    print("patched amd_family.h")


def patch_family_names(root: Path) -> None:
    path = root / "src/amd/common/ac_family.c"
    if not path.is_file():
        path = root / "src/amd/common/amd_family.c"
    text = read(path)
    if "CHIP_GLADIUS" in text:
        print("family names already have Gladius")
        return
    old = '   case CHIP_BONAIRE:\n      return "bonaire";\n'
    new = (
        '   case CHIP_BONAIRE:\n      return "bonaire";\n'
        '   case CHIP_LIVERPOOL:\n      return "liverpool";\n'
        '   case CHIP_GLADIUS:\n      return "gladius";\n'
    )
    write(path, replace_once(text, old, new, str(path)))
    print(f"patched {path.name} family names")


def patch_addrlib(root: Path) -> None:
    path = root / "src/amd/addrlib/src/amdgpu_asic_addr.h"
    text = read(path)
    if "AMDGPU_STARSHP_RANGE" in text:
        print("addrlib already has STARSHP")
        return
    text = replace_once(
        text,
        "#define AMDGPU_SPOOKY_RANGE     0x41, 0x81\n",
        "#define AMDGPU_SPOOKY_RANGE     0x41, 0x61\n"
        "#define AMDGPU_STARSHA_RANGE    0x61, 0x71\n"
        "#define AMDGPU_STARSHP_RANGE    0x71, 0x81\n",
        "addrlib SPOOKY range",
    )
    text = replace_once(
        text,
        "#define ASICREV_IS_SPOOKY(r)           ASICREV_IS(r, SPOOKY)\n",
        "#define ASICREV_IS_SPOOKY(r)           ASICREV_IS(r, SPOOKY)\n"
        "#define ASICREV_IS_STARSHA(r)           ASICREV_IS(r, STARSHA)\n"
        "#define ASICREV_IS_STARSHP(r)           ASICREV_IS(r, STARSHP)\n",
        "addrlib ASICREV SPOOKY",
    )
    write(path, text)
    print("patched amdgpu_asic_addr.h (STARSHA/STARSHP)")


def patch_ac_gpu_info(root: Path) -> None:
    path = root / "src/amd/common/ac_gpu_info.c"
    text = read(path)
    if "CHIP_GLADIUS" not in text:
        text = replace_once(
            text,
            "      identify_chip2(SPOOKY, KAVERI);\n",
            "      identify_chip2(SPOOKY, KAVERI);\n"
            "      identify_chip2(STARSHA, LIVERPOOL);\n"
            "      identify_chip2(STARSHP, GLADIUS);\n",
            "identify STARSHP",
        )
        # Every CHIP_BONAIRE case that is a fall-through GPU list should also
        # accept Liverpool/Gladius. Keep the transform conservative and explicit.
        replacements = [
            (
                "   case CHIP_BONAIRE:\n   case CHIP_KAVERI:\n",
                "   case CHIP_BONAIRE:\n   case CHIP_LIVERPOOL:\n   case CHIP_GLADIUS:\n   case CHIP_KAVERI:\n",
            ),
            (
                "   case CHIP_BONAIRE:\n   case CHIP_HAWAII:\n",
                "   case CHIP_BONAIRE:\n   case CHIP_LIVERPOOL:\n   case CHIP_GLADIUS:\n   case CHIP_HAWAII:\n",
            ),
        ]
        for old, new in replacements:
            if old in text:
                text = text.replace(old, new)
        if "case CHIP_GLADIUS:" not in text or text.count("case CHIP_GLADIUS:") < 2:
            die("ac_gpu_info.c: CHIP_GLADIUS cases not inserted")
        raster = (
            "   case CHIP_BONAIRE:\n"
            "   case CHIP_POLARIS11:\n"
            "   case CHIP_POLARIS12:\n"
            "      raster_config = 0x16000012;\n"
            "      raster_config_1 = 0x00000000;\n"
            "      break;\n"
        )
        raster_new = (
            raster
            + "   case CHIP_LIVERPOOL:\n"
            + "      raster_config = 0x2a00161a;\n"
            + "      raster_config_1 = 0x00000000;\n"
            + "      break;\n"
            + "   case CHIP_GLADIUS:\n"
            + "      raster_config = 0x2a00161a;\n"
            + "      raster_config_1 = 0x0000002e;\n"
            + "      break;\n"
        )
        text = replace_once(text, raster, raster_new, "raster_config")
        write(path, text)
        print("patched ac_gpu_info.c (identify + GS/L2 + raster)")
    else:
        print("ac_gpu_info.c already has CHIP_GLADIUS")

    # libdrm 2.4.104 on this console has no video-caps query.
    text = read(path)
    if MARKER_VIDEO not in text:
        text2, n = re.subn(
            r"   if \(info->drm_minor >= 41\) \{\n.*?   \}\n\n   /\* Add some margin of error",
            f"   {MARKER_VIDEO}\n\n   /* Add some margin of error",
            text,
            count=1,
            flags=re.S,
        )
        if n != 1:
            die("ac_gpu_info video-caps block missing")
        write(path, text2)
        print("patched ac_gpu_info.c (skip video caps)")


def patch_llvm(root: Path) -> None:
    path = root / "src/amd/llvm/ac_llvm_util.c"
    text = read(path)
    if "CHIP_GLADIUS" not in text:
        old = '   case CHIP_BONAIRE:\n      return "bonaire";\n'
        new = (
            '   case CHIP_BONAIRE:\n      return "bonaire";\n'
            '   case CHIP_LIVERPOOL:\n      return "bonaire";\n'
            '   case CHIP_GLADIUS:\n      return "bonaire";\n'
        )
        text = replace_once(text, old, new, "llvm processor name")
    if MARKER_LLVM not in text:
        old = (
            '   snprintf(features, sizeof(features), "+DumpCode%s%s%s",\n'
            '            LLVM_VERSION_MAJOR >= 11 ? "" : ",-fp32-denormals,+fp64-denormals",\n'
        )
        if old not in text:
            die("ac_llvm_util.c: features snprintf missing")
        # After the target machine is created, CI/Gladius LLVM still has ADDR64.
        # Force MUBUF for global even if a future LLVM defaults FLAT-for-global.
        feat_old = (
            '            tm_options & AC_TM_PROMOTE_ALLOCA_TO_SCRATCH ? ",-promote-alloca" : "");\n'
        )
        feat_new = (
            '            tm_options & AC_TM_PROMOTE_ALLOCA_TO_SCRATCH ? ",-promote-alloca" : "");\n'
            f"   {MARKER_LLVM}\n"
            "   if (family == CHIP_LIVERPOOL || family == CHIP_GLADIUS) {\n"
            "      strncat(features, \",-flat-for-global\", sizeof(features) - strlen(features) - 1);\n"
            "   }\n"
        )
        text = replace_once(text, feat_old, feat_new, "llvm features")
        if "string.h" not in text:
            text = text.replace('#include "ac_llvm_util.h"\n', '#include "ac_llvm_util.h"\n#include <string.h>\n', 1)
    if text != read(path):
        write(path, text)
        print("patched ac_llvm_util.c (bonaire CPU + -flat-for-global)")
    else:
        print("ac_llvm_util.c already patched")


def patch_null_winsys(root: Path) -> None:
    path = root / "src/amd/vulkan/winsys/null/radv_null_winsys.c"
    if not path.is_file():
        print("skip radv_null_winsys.c (missing)")
        return
    text = read(path)
    if "CHIP_GLADIUS" in text:
        print("radv_null_winsys.c already has Gladius")
        return
    old = "   [CHIP_BONAIRE] = {0x6640, 4, true},\n"
    # Mesa 21.1.8 uses no spaces after commas in this table.
    if old not in text:
        old = "   [CHIP_BONAIRE] = { 0x6640, 4, true },\n"
    new = (
        old
        + "   [CHIP_LIVERPOOL] = {0x9920, 2, false},\n"
        + "   [CHIP_GLADIUS] = {0x9924, 4, false},\n"
    )
    write(path, replace_once(text, old, new, "radv_null_winsys"))
    print("patched radv_null_winsys.c")


def patch_aco_mubuf(root: Path) -> None:
    path = root / "src/amd/compiler/aco_instruction_selection.cpp"
    text = read(path)
    if MARKER_ACO in text:
        print("ACO MUBUF already patched")
        return

    def sub(old: str, new: str, label: str) -> None:
        nonlocal text
        if old not in text:
            die(f"ACO {label}: pattern missing")
        text = text.replace(old, new, 1)

    sub(
        "   bool use_mubuf = bld.program->chip_class == GFX6;\n",
        f"   {MARKER_ACO}\n"
        "   /* GFX6 and PS4 GFX7: FLAT hangs Gladius; keep MUBUF-addr64. */\n"
        "   bool use_mubuf = bld.program->chip_class <= GFX7;\n",
        "global_load use_mubuf",
    )
    sub(
        "      if ((ctx->program->chip_class == GFX6 || smem) && byte == 12)\n",
        "      if ((ctx->program->chip_class <= GFX7 || smem) && byte == 12)\n",
        "12-byte store split",
    )
    sub(
        "      if (ctx->options->chip_class >= GFX7) {\n"
        "         unsigned offset = offsets[i];\n",
        "      if (ctx->options->chip_class >= GFX8) {\n"
        "         unsigned offset = offsets[i];\n",
        "store_global FLAT gate",
    )
    sub(
        "         assert(ctx->options->chip_class == GFX6);\n"
        "\n"
        "         aco_opcode op = get_buffer_store_op(write_datas[i].bytes());\n",
        "         assert(ctx->options->chip_class <= GFX7);\n"
        "\n"
        "         aco_opcode op = get_buffer_store_op(write_datas[i].bytes());\n",
        "store_global MUBUF assert",
    )
    sub(
        "   if (ctx->options->chip_class >= GFX7) {\n"
        "      bool global = ctx->options->chip_class >= GFX9;\n",
        "   if (ctx->options->chip_class >= GFX8) {\n"
        "      bool global = ctx->options->chip_class >= GFX9;\n",
        "global_atomic FLAT gate",
    )
    sub(
        "      assert(ctx->options->chip_class == GFX6);\n"
        "\n"
        "      switch (instr->intrinsic) {\n"
        "         case nir_intrinsic_global_atomic_add:\n"
        "            op32 = aco_opcode::buffer_atomic_add;\n",
        "      assert(ctx->options->chip_class <= GFX7);\n"
        "\n"
        "      switch (instr->intrinsic) {\n"
        "         case nir_intrinsic_global_atomic_add:\n"
        "            op32 = aco_opcode::buffer_atomic_add;\n",
        "global_atomic MUBUF assert",
    )
    sub(
        "      } else if (ctx->options->chip_class >= GFX7) {\n"
        "         /* addr += private_segment_buffer + sample_pos_offset */\n",
        "      } else if (ctx->options->chip_class >= GFX8) {\n"
        "         /* addr += private_segment_buffer + sample_pos_offset */\n",
        "sample_pos FLAT gate",
    )
    sub(
        "         assert(ctx->options->chip_class == GFX6);\n"
        "\n"
        "         uint32_t rsrc_conf = S_008F0C_NUM_FORMAT(V_008F0C_BUF_NUM_FORMAT_FLOAT) |\n",
        "         assert(ctx->options->chip_class <= GFX7);\n"
        "\n"
        "         uint32_t rsrc_conf = S_008F0C_NUM_FORMAT(V_008F0C_BUF_NUM_FORMAT_FLOAT) |\n",
        "sample_pos MUBUF assert",
    )
    write(path, text)
    print("patched aco_instruction_selection.cpp (GFX7 MUBUF-addr64)")


def patch_compute_ib(root: Path) -> None:
    path = root / "src/amd/vulkan/winsys/amdgpu/radv_amdgpu_cs.c"
    text = read(path)
    if MARKER_IB in text:
        print("compute IB already patched")
        return
    if "bool use_ib_bos;" not in text:
        text = replace_once(
            text,
            "   bool is_chained;\n",
            "   bool is_chained;\n   bool use_ib_bos; /* PS4: may differ from ws for compute */\n",
            "cs use_ib_bos field",
        )
    old = "   cs->ws = radv_amdgpu_winsys(ws);\n   radv_amdgpu_init_cs(cs, ring_type);\n\n   if (cs->ws->use_ib_bos) {"
    new = (
        "   cs->ws = radv_amdgpu_winsys(ws);\n"
        "   radv_amdgpu_init_cs(cs, ring_type);\n"
        "\n"
        f"   {MARKER_IB}\n"
        "   cs->use_ib_bos = cs->ws->use_ib_bos;\n"
        "   {\n"
        "      const uint32_t pci = cs->ws->info.pci_id;\n"
        "      if (pci >= 0x9920u && pci <= 0x9924u && cs->hw_ip == AMDGPU_HW_IP_COMPUTE)\n"
        "         cs->use_ib_bos = false; /* MEC hangs on chained compute IBs (rtyker F-C1) */\n"
        "   }\n"
        "   if (cs->use_ib_bos) {"
    )
    text = replace_once(text, old, new, "cs create")
    text = text.replace("cs->ws->use_ib_bos", "cs->use_ib_bos")
    text = text.replace(
        "   cs->use_ib_bos = cs->use_ib_bos;",
        "   cs->use_ib_bos = cs->ws->use_ib_bos;",
        1,
    )
    write(path, text)
    print("patched radv_amdgpu_cs.c (per-CS use_ib_bos, PS4 compute off)")


def patch_radv_bonaire_bugs(root: Path) -> None:
    """Gladius is Bonaire-class; keep the same IA/tess workarounds."""
    pipe = root / "src/amd/vulkan/radv_pipeline.c"
    text = read(pipe)
    old = (
        "           device->physical_device->rad_info.family == CHIP_BONAIRE) &&\n"
    )
    new = (
        "           device->physical_device->rad_info.family == CHIP_BONAIRE ||\n"
        "           device->physical_device->rad_info.family == CHIP_LIVERPOOL ||\n"
        "           device->physical_device->rad_info.family == CHIP_GLADIUS) &&\n"
    )
    if "family == CHIP_GLADIUS) &&" not in text:
        write(pipe, replace_once(text, old, new, "radv_pipeline Bonaire tess"))
        print("patched radv_pipeline.c (Bonaire-class tess)")
    else:
        print("radv_pipeline.c already has Gladius tess workaround")

    cmd = root / "src/amd/vulkan/si_cmd_buffer.c"
    text = read(cmd)
    old = "      if (family == CHIP_BONAIRE && ia_switch_on_eoi && (instanced_draw || indirect_draw))\n"
    new = (
        "      if ((family == CHIP_BONAIRE || family == CHIP_LIVERPOOL || family == CHIP_GLADIUS) &&\n"
        "          ia_switch_on_eoi && (instanced_draw || indirect_draw))\n"
    )
    if "family == CHIP_GLADIUS) &&" not in text:
        write(cmd, replace_once(text, old, new, "si_cmd_buffer Bonaire instancing"))
        print("patched si_cmd_buffer.c (Bonaire-class instancing)")
    else:
        print("si_cmd_buffer.c already has Gladius instancing workaround")


def patch_radv_no_predication(root: Path) -> None:
    """Liverpool/Gladius CP fw v16 wedges on SET_PREDICATION (BOOL64).

    2026-12-20 RADV hang dump (WoW Forever, Dx11 device up): the last trace
    point the CP reached is right before the first SET_PREDICATION of a
    predicated fast-clear-eliminate (CB_ELIMINATE_FAST_CLEAR, RGBA16F, CMASK).
    GRBM: CP_BUSY=1, every gfx block idle, CB_CLEAN=0 -> ring gfx timeout.
    `nofastclears` does not help: the FCE pass is still emitted (predicated).
    Fix: never predicate, hide VK_EXT_conditional_rendering, and drop
    single-sample CMASK so no FCE pass exists at all.
    Opt back in: RADV_PS4_PREDICATION=1 / RADV_PS4_CMASK=1.
    """
    fc = root / "src/amd/vulkan/radv_meta_fast_clear.c"
    text = read(fc)
    marker = "RADV_PS4_PREDICATION"
    if marker not in text:
        old = "   if (use_predication) {\n      uint64_t pred_offset = decompress_dcc ? image->dcc_pred_offset : image->fce_pred_offset;\n      pred_offset += 8 * subresourceRange->baseMipLevel;\n\n      old_predicating"
        new = "   /* PS4: CP fw v16 hangs on SET_PREDICATION. */\n   if (!getenv(\"RADV_PS4_PREDICATION\"))\n      use_predication = false;\n\n" + old
        text = replace_once(text, old, new, "radv_emit_color_decompress predication")
        if "#include <stdlib.h>" not in text:
            text = "#include <stdlib.h>\n" + text
        write(fc, text)
        print("patched radv_meta_fast_clear.c (no FCE/DCC predication)")
    else:
        print("radv_meta_fast_clear.c already unpredicated")

    dev = root / "src/amd/vulkan/radv_device.c"
    text = read(dev)
    if marker not in text:
        text = replace_once(
            text,
            "      .EXT_conditional_rendering = true,\n",
            "      .EXT_conditional_rendering = getenv(\"RADV_PS4_PREDICATION\") != NULL,\n",
            "radv_device conditional_rendering ext",
        )
        text = replace_once(
            text,
            "         features->conditionalRendering = true;\n",
            "         features->conditionalRendering = getenv(\"RADV_PS4_PREDICATION\") != NULL;\n",
            "radv_device conditionalRendering feature",
        )
        write(dev, text)
        print("patched radv_device.c (conditional rendering off)")
    else:
        print("radv_device.c already hides conditional rendering")

    img = root / "src/amd/vulkan/radv_image.c"
    text = read(img)
    if "RADV_PS4_CMASK" not in text:
        text = replace_once(
            text,
            "   if (!surf->cmask_size || surf->cmask_offset || surf->bpe > 8 || image->info.levels > 1 ||\n",
            "   if (!getenv(\"RADV_PS4_CMASK\") ||\n"
            "       !surf->cmask_size || surf->cmask_offset || surf->bpe > 8 || image->info.levels > 1 ||\n",
            "radv_image single-sample cmask",
        )
        if "#include <stdlib.h>" not in text:
            text = "#include <stdlib.h>\n" + text
        write(img, text)
        print("patched radv_image.c (no single-sample CMASK)")
    else:
        print("radv_image.c already drops single-sample CMASK")


def patch_meson_libdrm(root: Path) -> None:
    path = root / "meson.build"
    text = read(path)
    changed = False
    if ">=2.4.105" in text:
        text = text.replace(">=2.4.105", ">=2.4.104")
        changed = True
    if "_drm_amdgpu_ver = '2.4.105'" in text:
        text = text.replace("_drm_amdgpu_ver = '2.4.105'", "_drm_amdgpu_ver = '2.4.104'")
        changed = True
    if changed:
        write(path, text)
        print("relaxed meson libdrm floor to 2.4.104")
    else:
        print("meson libdrm floor already relaxed or absent")


def main() -> None:
    if len(sys.argv) != 2:
        die(f"usage: {sys.argv[0]} MESA_SRC")
    root = Path(sys.argv[1])
    if not (root / "meson.build").is_file():
        die(f"not a Mesa tree: {root}")
    patch_pci_ids(root)
    patch_amd_family(root)
    patch_family_names(root)
    patch_addrlib(root)
    patch_ac_gpu_info(root)
    patch_llvm(root)
    patch_null_winsys(root)
    patch_aco_mubuf(root)
    patch_compute_ib(root)
    patch_radv_bonaire_bugs(root)
    patch_radv_no_predication(root)
    patch_meson_libdrm(root)
    print("PS4 sidecar patches applied")


if __name__ == "__main__":
    main()
