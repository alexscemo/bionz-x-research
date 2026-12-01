# External receipt: a6000 Mods menu (Look, PhotonBin 6MP) on ILCE-6000 FW 3.21 — 2026-11-30 / 2026-12-01

External contributor receipt. It is not a numbered upstream milestone and does not advance the a6400
status. Body: one **ILCE-6000** (`CXD90014`), firmware **3.21** (read with `pmca-console info`),
plus the `sony-a6000` QEMU machine ([external-a6000-emulator](../external-a6000-emulator/README.md))
on a NAND clone.

Mods: [`mods/a6000/mods_menu`](../../../mods/a6000/mods_menu/README.md) and
[`mods/a6000/photon_bin_6mp`](../../../mods/a6000/photon_bin_6mp/README.md). Everything is RAM-only:
nothing was written to internal flash, and a power cycle is stock.

Labels: **[P]** physically observed on the camera, **[E]** emulator, **[H]** host test,
**[S]** static analysis, **[I]** inference.

## Inputs (official `Update_ILCE6000V321.exe`, unpacked with fwtool)

| File | SHA-256 |
| --- | --- |
| `av-cam.bin` (`nflasha3`) | `b60c845ccb90c0ff86b7f62f1f3f2ecda714aa20c37805959ebee2b429e56bb9` |
| `lib/viewUnified2.so` | `7fbfa8539717ba3dca0cb5a82cf976b50a2b97443972fe321a064cbb09a75588` |
| `lib/libObj.so` | `8e8a937aed23c2783e7bbee8a4afa2fb4bcd897606f190b17dccadd207d05b6a` |
| `lib/libmpr.so` | `9a74a3bb42836559888509b6113d281b85ae53b03eb9cdf4a965eafb545e4c30` |
| `lib/CautionConfig.so` | `1ad489b97362dca2943bdd35b3d2bbf8ea8400164873cd65eb7afb97d62f9f39` |
| `lib/libptp.so` | `3f1545bce28d724620885ecd250f8ef8f1175ae58503aa1b212074b22e223113` |
| `lib/libHapiLib.so` | `392db25e72a4a20175b608ab07285816e6ab42290d98cac8273757341f546715` |
| `lib/libmprdummy.so` | `335410c77d1d35fb49cff36d3c81163cb5a8d071f3f7ca3fd201da03d5e798a0` |
| `share/app/string_english.uxc` | `297505316b879ab4b09939b27458143f315309b9bd8625e560aad4aafd2be247` |

Tools: clang/ld.lld (armv7a, Thumb-2, `-Os`, no FPU, no runtime helpers), llvm-objdump, rizin,
Python 3.

Camera access:
- OpenMemories-Tweak 0.11 (`80a61a3a…`), installed with Sony-PMCA-RE `install -f`. On macOS this needs
  root, because Mass Storage mode is held by the OS driver.
- Telnet for root commands and Android platform-tools adb for files, over a phone hotspot (the first
  Wi-Fi network blocked traffic between devices).

## 1. Mods menu

- [S] The live MENU calls viewUnified2's `CmnViewProcessDataMgr` through its vtable (address point
  `viewUnified2+0x452e80`). Stock targets: getValue `+0x1b475b`, isGrayedOut `+0x1b4697`,
  isValueGrayedOut `+0x1b467f`, isCurrentValueInvalid `+0x1b463f`, setValue `+0x1b460f`.
  `cmn_view_processDataMgr.so` is not mapped in im.elf.
- [S/E] Menu tree 29 (Backup `0x1070316` == 29), Setup page 6 node `viewUnified2+0x4c63b0`. Page nodes
  are `CmnViewSettingNode` (0x28 B: vptr, kids, count, props, parent); props are sorted
  `{id, type, value}` lists.
- [E] The installer appends three row nodes; their kids array replaces the page's. Rows render, and
  setValue reaches the handlers. Revert restores every byte: the page returns to its 3 stock visible
  rows, and the vtable slots go back to stock.
- [P] On the camera, the read-only probe matched the emulator: same library offsets, 4 page entries,
  stock On/Off property lists. The page's entries pointed at runtime copies and its parent was set,
  because the menu tree had already been built that boot. The installer keeps the live entries.
  **All three rows appeared on Setup page 6.**
- [P] The PerfFix row toggled On/Off without problems on the camera. It is a test row: no PerfFix
  hooks were installed, so it only stored its own state. The a6000 PerfFix port itself ran only in
  the emulator, where it worked mechanically but made no visible difference.

## 2. Look

ISP parts and writers come from the a6000 look kit (`mods/a6000/look`, `docs/a6000/ISP_REGISTER_MAP.md`):
- gamma SRAM PA `0xF3215300`, writer av-cam PA `0x83b67414`;
- matrix PA `0xF321550C`, setter av-cam PA `0x83b675e0`.

[S] The writer bytes in the 3.21 image are `00f5a830…` and `70b50c46…`, as documented.

- [H] `test_look`:
  - LogC3/AWG3 reproduces the look kit's camera-applied matrix exactly, from the documented stock.
  - Classic Chrome matches upstream `transform_cc_matrix` exactly, and its curve is within 1 code of
    1023 of `transform_fc_curve` (65-knot table).
  - Black & White gives three identical rows summing to 1024.
- [E] Every option and transition was read back from the guest with `gammamod`. In detail:
  - S-Log2 freezes only the gamma writer, and B&W only the matrix setter.
  - Switching between options restores the stock curve before saving it again.
  - Classic Chrome's SRAM equals the host-computed curve word for word.
  - Off restores all 96 stock gamma words and both writers.
  - A RAW+JPEG still taken with LogC3 and with Classic Chrome on was written, and the curve stayed.
  - The emulator's stock matrix reads all zero, so no matrix was written there: the handler skips an
    all-zero matrix by design.
- [P] **Look > LogC3 flattened the live view.** `status` on the camera:
  - `applied=LogC3 err=0 froze_gamma=1 froze_mtx=1 mtx_written=1`
  - saved (stock, Standard) matrix `[1292,-180,-88,-44,1340,-272,-24,-108,1156]`. This is the stock
    `ISP_REGISTER_MAP.md` §3.2 records.
  - written matrix `[801,239,-16,9,1037,-22,-4,106,922]`. This is the AWG3 matrix the look kit
    applied by hand.
- Not checked on the camera: S-Log2, B&W and Classic Chrome output in JPEGs; video with a look on.

## 3. PhotonBin 6MP

- [S] `dcf_Lib::WriteRawFile` is at libmpr `+0x381a18`; its literal `0x381cf8` points to
  "dcf_Lib::WriteRawFile Start". There are two callers (file write, and in-memory build).
  - `SI+0x69c` → `[exif+0x178]` → tag `0x117`, and the written length.
  - rawMain comes from an RW `MAP_SHARED` mmap of `/dev/stream2` (libObj `+0x929e5a`).
  - The raw SubIFD inputs are at `SI+0x678`.
  - `MakeRawInfoArea` (libObj `+0x92dad0`) has the same prologue as upstream's hook site, but the port
    hooks the writer instead.
- [S] The a6000 RAW SubIFD:
  - 6048x4024, bps 12, compression 32767, CFA RGGB, tone curve `0x7010` = (8000,10400,12900,14100);
  - columns 6024–6047 are padding;
  - black and white levels live only in the encrypted SR2 block (512 / 15360 in 14-bit units);
  - there are no BlackLevel/WhiteLevel/DefaultCrop tags.
- [H] `test_pb.py`: the camera's `pb_bin()` against an independent Python cRAW encoder, decoder and
  binning model gives 0 mismatches over 90,240 pixels for both kernels. A corrupted-input negative
  control is detected.
- [E] Off: a stock 24,576,000 B ARW, with the hook entered twice per shot. On: a 12,320,768 B ARW,
  where:
  - the SubIFD reads 3008x2008, bps 14, compression 1, RowsPerStrip 2008;
  - StripByteCounts is 12,080,128, the strip lies inside the file, and its tail is zero;
  - the IFD0 preview is byte-identical to the Off shot;
  - the JPEG's compressed image data is identical to the Off shot (78 EXIF bytes differ).

  The emulator's RAW is all zero, so the binned pixels are 512.
- [P] On the camera: 3 frames binned, with re-apply on the second call (`reapplied=2`). Off shots
  before and after were stock 24 MP files. `_DSC6670.ARW` (12,484,608 B):
  - SubIFD 3008x2008, bps 14, compression 1, RowsPerStrip 2008, strip inside the file;
  - channel means R/Gr/Gb/B 1450/1866/1868/831, black floor 513–519, nothing clipped;
  - a downscale of the binned RAW matches the camera's own JPEG of the shot at Pearson r = 0.988
    (vertically flipped control: −0.685).
- Not checked: high-ISO noise against a 24 MP frame downscaled to 6 MP; raw converters; the time the
  camera stays busy after a shot.

## 4. Real-camera transport findings

- [P] Busybox `telnetd` on the camera (via OpenMemories-Tweak) keeps the shell of a connection the client
  just closes. One command per connection, without `exit`, left about 470 shells; the camera then
  could not fork (`/proc/loadavg` 743 tasks, about 18 MB free). The first install died partway. A power
  cycle cleared it. With `exit` at the end of each command, 20 commands kept the task count at 500.
- [P] Raw telnet streams mangle NUL/`0xFF` bytes, so file pushes over telnet fail md5. adb pushes work;
  the shell user is uid 2000, so the working folder is made world-writable. `echo -ne '\xHH…'` chunks
  of up to 120 bytes per command also work (longer lines are dropped), and are kept as the telnet-only
  fallback.
- [P] `adb shell` runs as uid 2000 in Android's root and cannot read im.elf memory, so root commands
  stay on telnet.

## 5. Survey of the other upstream mods

[`docs/a6000/MODS_SURVEY.md`](../../a6000/MODS_SURVEY.md) lists every upstream mod and why it does or does
not apply to the a6000.

## 6. Limits and next boundary

- One camera body and one firmware. Every address is for 3.21 and checked against original bytes before
  any write.
- Look covers gamma and matrix only. The look kit's saturation, sharpness and WB registers remain
  experimental.
- The mods vanish at power-off. Upstream's SD persistent loading would make them reload at boot, but
  it writes `/etc` and `/setting` and needs a USB recovery path on the a6000 first. It was not attempted.
