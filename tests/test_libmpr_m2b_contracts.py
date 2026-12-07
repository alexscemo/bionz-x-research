"""Linked 0-stub Unicorn replay tests for libmpr.so M2B exports (E2771)."""
from __future__ import annotations

import hashlib
import json
import struct
import unittest
from pathlib import Path

from project_paths import PROJECT_ROOT

try:
    from elftools.elf.elffile import ELFFile
    import unicorn as uc
    from unicorn import arm_const as A

    HAVE_EMU = True
except ImportError:  # pragma: no cover
    HAVE_EMU = False

SHARD_PATH = PROJECT_ROOT / "docs/libmpr-map/shards/M2B_xavcs_mp4_muxer.json"

LIBMPR_PATH = Path("/tmp/a6400_lib/lib/libmpr.so")
LIBC_PATH = Path("/tmp/a6400_lib/a7/lib/libc-2.11.2.so")
LIBPTHREAD_PATH = Path("/tmp/a6400_lib/a7/lib/libpthread-2.11.2.so")

LIBMPR_SHA = "bb31351cbd546d88e8ff9bef006db75bd1dabfe3d2f67f359f04155cff9ab8af"
LIBC_SHA = "2b294f4c256aebb2746cacddefc39c33c448a0d7f18c2813daa54109c445b910"
LIBPTHREAD_SHA = "1b7d3584ae296dafa91c5c61c782299b4b0998452d1d4452a5c58dc5168de87d"

SYM_DUB = "_ZN15DubPlayRecToMp420GetFilterConfigParamEN9FltConfig14DefinitionTypeEN3MPR10DeviceTypeEmbmPNS0_10MovieWriteE"
SYM_XAVC = "_ZN6MsmAvi15SetXavcTvSystemEN3MPR8TvSystemE"
SYM_MP4 = "_ZN6MsmAvi14SetMp4TvSystemEN3MPR8TvSystemE"


def _sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _have_pinned_libs() -> bool:
    if not (HAVE_EMU and LIBMPR_PATH.is_file() and LIBC_PATH.is_file() and LIBPTHREAD_PATH.is_file()):
        return False
    return (
        _sha256(LIBMPR_PATH) == LIBMPR_SHA
        and _sha256(LIBC_PATH) == LIBC_SHA
        and _sha256(LIBPTHREAD_PATH) == LIBPTHREAD_SHA
    )


class TestM2BShardLedger(unittest.TestCase):
    def test_m2b_exports_promoted_to_spec_ready_with_e2771(self):
        shard = json.loads(SHARD_PATH.read_text(encoding="utf-8"))
        by_sym = {item["symbol"]: item for item in shard["exports"]}
        for sym in (SYM_DUB, SYM_XAVC, SYM_MP4):
            self.assertEqual(by_sym[sym]["state"], "SPEC_READY")
            self.assertIn("E2771", by_sym[sym]["evidence"])
        funcs = shard["functions"]
        self.assertEqual(funcs["total"], 10)
        self.assertEqual(funcs["located"], 2)
        self.assertEqual(funcs["decompiled"], 1)
        self.assertEqual(funcs["spec_ready"], 7)


@unittest.skipUnless(_have_pinned_libs(), "Pinned ILCE-6400 libmpr.so/libc/libpthread not staged in /tmp/a6400_lib")
class TestM2BLinkedUnicornReplay(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mu = uc.Uc(uc.UC_ARCH_ARM, uc.UC_MODE_ARM)
        cls._handles = []

        def load_so(path: Path, base: int):
            f = path.open("rb")
            cls._handles.append(f)
            data = f.read()
            f.seek(0)
            elf = ELFFile(f)
            max_va = max(
                ((s["p_vaddr"] + s["p_memsz"] + 0xFFF) & ~0xFFF)
                for s in elf.iter_segments()
                if s["p_type"] == "PT_LOAD"
            )
            cls.mu.mem_map(base, max_va)
            for s in elf.iter_segments():
                if s["p_type"] == "PT_LOAD":
                    cls.mu.mem_write(base + s["p_vaddr"], data[s["p_offset"] : s["p_offset"] + s["p_filesz"]])
            exp = {
                sym.name: base + sym["st_value"]
                for sym in elf.get_section_by_name(".dynsym").iter_symbols()
                if sym["st_shndx"] != "SHN_UNDEF" and sym["st_value"] != 0
            }
            return elf, exp

        libc_elf, cls.libc_exp = load_so(LIBC_PATH, 0x11200000)
        pth_elf, cls.pth_exp = load_so(LIBPTHREAD_PATH, 0x10800000)
        mpr_elf, cls.mpr_exp = load_so(LIBMPR_PATH, 0x02000000)
        all_exp = {**cls.libc_exp, **cls.pth_exp, **cls.mpr_exp}

        for elf, base in ((libc_elf, 0x11200000), (pth_elf, 0x10800000), (mpr_elf, 0x02000000)):
            dynsym = elf.get_section_by_name(".dynsym")
            for sn in (".rel.dyn", ".rel.plt"):
                sec = elf.get_section_by_name(sn)
                if not sec:
                    continue
                for r in sec.iter_relocations():
                    rt, addr = r["r_info_type"], base + r["r_offset"]
                    if rt == 23:
                        val = struct.unpack("<I", cls.mu.mem_read(addr, 4))[0]
                        cls.mu.mem_write(addr, struct.pack("<I", (base + val) & 0xFFFFFFFF))
                    elif rt in (21, 22, 2):
                        nm = dynsym.get_symbol(r["r_info_sym"]).name
                        if nm in all_exp:
                            v = all_exp[nm] + (struct.unpack("<I", cls.mu.mem_read(addr, 4))[0] if rt == 2 else 0)
                            cls.mu.mem_write(addr, struct.pack("<I", v & 0xFFFFFFFF))

        # Linux ARM kuser helpers: __kernel_cmpxchg (0xffff0fc0) & __kernel_get_tls (0xffff0fe0)
        cls.mu.mem_map(0xFFFF0000, 0x1000)
        cls.mu.mem_write(0xFFFF0FC0, struct.pack("<5I", 0xE5923000, 0xE0533000, 0x05821000, 0xE1A00003, 0xE12FFF1E))
        cls.mu.mem_write(0xFFFF0FE0, struct.pack("<2I", 0xEE1D0F70, 0xE12FFF1E))

        cls.stack = 0x20000000
        cls.stop = 0x3F000000
        cls.out = 0x21000000
        cls.tls = 0x22000000
        cls.mu.mem_map(cls.stack - 0x10000, 0x10000)
        cls.mu.mem_map(cls.stop, 0x1000)
        cls.mu.mem_map(cls.out, 0x10000)
        cls.mu.mem_map(cls.tls, 0x2000)
        cls.mu.reg_write(A.UC_ARM_REG_C13_C0_3, cls.tls + 0x1000)

    @classmethod
    def tearDownClass(cls):
        for f in getattr(cls, "_handles", []):
            f.close()

    def _call(self, va: int, args: list[int]) -> int:
        for i, reg in enumerate((A.UC_ARM_REG_R0, A.UC_ARM_REG_R1, A.UC_ARM_REG_R2, A.UC_ARM_REG_R3)):
            self.mu.reg_write(reg, args[i] if i < len(args) else 0)
        sp = self.stack
        if len(args) > 4:
            extra = args[4:]
            sp -= len(extra) * 4
            self.mu.mem_write(sp, struct.pack(f"<{len(extra)}I", *extra))
        self.mu.reg_write(A.UC_ARM_REG_SP, sp)
        self.mu.reg_write(A.UC_ARM_REG_LR, self.stop)
        self.mu.emu_start(va, self.stop, count=200000)
        return self.mu.reg_read(A.UC_ARM_REG_R0)

    def test_dubplayrectomp4_get_filter_config_param(self):
        fn = self.mpr_exp[SYM_DUB]
        self.mu.mem_write(self.out, b"\xAA" * 0x24)
        self._call(fn, [0, 0, 1, 0x600000, 0, 0x200, self.out])
        mw = struct.unpack("<8I2H", self.mu.mem_read(self.out, 0x24))
        self.assertEqual(mw, (0x1, 0x1, 0x100000, 0x18000, 0x18000, 0x18000, 0, 0, 0, 0))

        self.mu.mem_write(self.out, b"\xAA" * 0x24)
        self._call(fn, [0, 2, 2, 0x600000, 1, 0x200, self.out])
        mw2 = struct.unpack("<8I2H", self.mu.mem_read(self.out, 0x24))
        self.assertEqual(mw2, (0x6, 0x380000, 0x400000, 0x600000, 0x400000, 0x400000, 0x1, 0x0, 0x101, 0x0))

        self.mu.mem_write(self.out, b"\xAA" * 0x24)
        self._call(fn, [0, 1, 7, 0x600000, 1, 0x200, self.out])
        mw3 = struct.unpack("<8I2H", self.mu.mem_read(self.out, 0x24))
        self.assertEqual(mw3, (0x1, 0x8CCCCD, 0x800000, 0x80000, 0x600000, 0x80000, 0x1, 0x0, 0x101, 0x0))

    def test_msmav_set_xavc_and_mp4_tv_system(self):
        obj = self.out + 0x100
        self.mu.mem_write(obj, b"\x00" * 0x80)
        self.assertEqual(self._call(self.pth_exp["pthread_mutex_init"], [obj + 0x10, 0]), 0)
        self.assertEqual(self._call(self.mpr_exp[SYM_XAVC], [obj, 0x12345678]), 0)
        self.assertEqual(self._call(self.mpr_exp[SYM_MP4], [obj, 0x9ABCDEF0]), 0)
        self.assertEqual(struct.unpack("<I", self.mu.mem_read(obj + 0x58, 4))[0], 0x9ABCDEF0)
        self.assertEqual(struct.unpack("<I", self.mu.mem_read(obj + 0x60, 4))[0], 0x12345678)
        self.assertEqual(struct.unpack("<I", self.mu.mem_read(obj + 0x10, 4))[0], 0)


if __name__ == "__main__":
    unittest.main()
