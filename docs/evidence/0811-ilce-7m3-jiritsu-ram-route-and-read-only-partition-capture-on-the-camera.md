# E0811 — ILCE-7M3 4.04 on the camera: a Jiritsu `SET_FILE2` libJit.so constructor runs a RAM-only worker, the four updater partitions are byte-identical, and the Mod Loader v2 reference layout holds

Date: 2026-12-01. **Physical**: the owner's own a7 III on firmware 4.04 (Setup → Version, owner-read), one
macOS host, two Jiritsu service sessions. The owner approved the plan, the code and every phase that touched
the camera; the host steps that need root were run by the owner. This record extends
[E0808](0808-ilce-7m3-volatile-ram-launcher-libjiritsu-404-and-hooked-smod-in-qemu.md) and
[E0810](0810-ilce-7m3-self-contained-ram-kit-libjit-and-persistent-state-lock-in-qemu.md), whose RAM route
had only run in QEMU with an `LD_PRELOAD` stand-in.

Labels: [C] confirmed by a receipt of the run or by the files; [I] inference; [A] assumption.

## 0. Short answer

- [C] **The libJiritsu `SET_FILE2` route works on the camera.** Jiritsu `MOUNT` (`00 00`), `SET_FILE_PATH` +
  `SET_FILE2` of `/tmp/jiritsu/libJit.so` made the 4.04 firmware load our library, and its `DT_INIT`
  constructor started `/bin/sh -c <worker>` as uid 0. The constructor is the E0808 design
  (`vfork`, `setsid`, close fds 3..255, `execve`), with the worker script embedded instead of a path. The host
  deleted `libJit.so` with `FILE_DELETE2` right after `SET_FILE2` returned; the worker kept running, and
  `im.elf` (pid 163) was still alive while it ran.
- [C] **A RAM-only data channel exists without new NAND writes.** The worker mounted its own tmpfs on the
  stock read-only directory `/tmp_bt` (`nosuid,nodev,noexec,size=3m`). The host read files from it with
  `GET_FILE2` and removed them with `FILE_DELETE2`, both with the path `../../tmp_bt/<name>` relative to the
  Jiritsu base (out-of-base names are accepted, see section 4). On exit the worker unmounted `/tmp_bt`, and
  after `stop` the camera re-enumerated as `054C:0C02` by itself.
- [C] **Read-only partition capture, 15/15 verified.** The worker read 14 `/dev/nflasha*` partitions and the
  first MiB of `/dev/nflasha` with `busybox dd` (read-only open) in 512 KiB chunks. Every chunk's SHA-1
  computed on the camera matched the received bytes, three chunks per partition were re-read and matched, and
  a SHA-256 of each whole partition computed on the camera in a separate read matched the assembled file.
  `nflasha2` (`/setting`), `nflasha11` (`/log`), `nflasha12` (`/cert`) and `nflasha23` (PMBP) were never read.
- [C] **The emulator's partitions are the camera's.** The camera's `nflasha3` (`/system`), `nflasha5` (`/wbi`),
  `nflasha7` (`/`) and `nflasha15` (`/usr`) are byte-identical to the 4.04 updater images that the
  `sony-a7m3` QEMU machine boots, followed only by zero bytes up to the partition size (section 3.2).
- [C] **The Mod Loader v2 reference layout is valid on the camera.** The live `/proc/163/maps` of `im.elf`
  maps all 90 libraries of `tools/native_camera/mlv2/reference_layout_ilce7m3.txt` from the same files (device
  and inode) with the same segment structure; only the bases differ, which the core already handles. The one
  relocated word of the 4.04 RearLcd60fps build (`libbackup.so +0x1213`) falls inside the same library on the
  camera (section 3.3).
- [C] **Persistent state unchanged.** `/etc/ld.so.preload` was absent before and after, the nine top-level
  files of `/setting` had the same SHA-256 before and after, and `/tmp/jbusy` was absent before and after.
- [C] **The anonymous mapping after a library is not its bss.** For 27 of the 90 libraries the anonymous mapping
  that follows the library differs between the QEMU capture and the camera, because the kernel merges a
  neighbour into it. `tools/research/pack_mod_v2.read_layout` took that whole mapping as the library's bss; it
  now stops at the library's own ELF bss when the layout has a bss sidecar (section 5).
- Not shown: E0810's C constructor (`ram_kit_ilce7m3.c`), a guard install into `im.elf`, the "Mods" tab, or
  whether code injected into `im.elf` survives leaving service mode. Nothing of Mod Loader v2 ran on the camera.

## 1. Host, inputs and tools

| item | value |
| --- | --- |
| host | macOS 27.2.1 (arm64), Python 3.15.2 (`-I`), Sony-PMCA-RE checkout `research/zve10` (`senserShellCommand`, libusb) |
| camera | owner's ILCE-7M3, firmware 4.04; SD cards removed; Mass Storage `054C:0C02` → service `054C:0336` |
| reference images | 4.04 updater `0700_part_image/dev/nflasha{3,5,7,15}` (the E0807/E0808 boot inputs) |
| reference layout | `tools/native_camera/mlv2/reference_layout_ilce7m3.txt` (QEMU cold boot, E0808) |

The capture tools are the owner's own MIT code and are **not part of this repository**; their identities:

| file | bytes / role | SHA-256 |
| --- | --- | --- |
| `a7m3_jiritsu_dump.py` | host driver: build, QEMU / simulated / Senser channels, per-phase confirmation | `43055e28e176bee5e33dbad8ffcd79b321e64af46d14a3a8af17dffab2d0f471` |
| `a7m3_dump_loader.S` | Thumb `DT_INIT` constructor (E0808 `jiritsu_ram_loader_ilce7m3.S` with the worker embedded) | `88a48440e4ea1ad465c7f28be101c55d7cfaf085dde3f34e3ee53825477e3745` |
| `libJit.so`, quick plan | 4,584 B | `cd0bd5269b8e8b297f5b090b775abef1019236261de523be71e641a01a8183cf` |
| `libJit.so`, full plan | 6,016 B | `3ae2153da9fd8e14e65690640291fd052b042a55a9ca5b84cb9e9833ddb48442` |
| worker (busybox `ash`, full plan) | embedded in the full-plan `libJit.so` | `f557d4524dd54a8b7beaadf494468ce877d61b5133c56d5f299442b889e45cc4` |
| `compare_layout.py` | reference layout vs live maps | `10cd9563a4d54175bc6134c5bc00a903d1594c50b907c788dac86933e8a95a42` |
| `verify_dump_privacy.py` | privacy audit and updater comparison | `5914099ce156b8a3a7824efda35ba336a38e34fc9afcc79aa642d1dc72673cd5` |

The loaders were built with host clang and the single-object linker of E0806/E0807, qualified in Unicorn
(the constructor's system calls) and run end to end in QEMU `sony-a7m3` (run157), where the stand-in triggers
the constructor and the assembled partitions were compared with SHA-256 values computed inside the guest.

## 2. Procedure and policy

Jiritsu codes on 4.04 (AdjustControl category `0x1001`, command `0x4000 | code`): `MOUNT` `0x02`,
`SET_FILE_PATH` `0x0F`, `SET_FILE2` `0x10`, `GET_FILE2` `0x11`, `FILE_DELETE2` `0x12`.

1. Host: unmount the camera's disks, enter service mode and authenticate (`senserShellCommand`).
2. `MOUNT 00 00`; `SET_FILE_PATH /tmp/jiritsu/libJit.so`; `SET_FILE2 00 ff 00 + <libJit.so>`; `FILE_DELETE2`
   of `libJit.so`.
3. The worker writes `hello`, then the PRE persistent-state receipt, then for each planned partition a
   metadata item and one 512 KiB data item at a time into `/tmp_bt`. Chunks that are all zero or all `0xFF`
   are reported by SHA-1 only. The host polls with `GET_FILE2`, checks the SHA-1, and acknowledges with
   `FILE_DELETE2`; the worker publishes the next item only after the acknowledgement and stops after
   300 s without one. A deleted `a` item stops the worker.
4. POST receipt, `umount /tmp_bt`, `MOUNT 00 01`, `stop`.

Policy enforced by the worker: open `/dev/nflasha*` only for reading, refuse `nflasha2`, `nflasha11`,
`nflasha12` and `nflasha23` even if listed, write only inside its own tmpfs, and record
`/etc/ld.so.preload`, `/tmp/jbusy` and a SHA-256 manifest of `/setting`'s top-level files before and after.

| run (UTC) | plan | result |
| --- | --- | --- |
| 2026-12-01 01:04:31–01:05:34 | quick (`libJit.so` `cd0bd526…`) | complete; state unchanged; cleanup complete |
| 2026-12-01 01:07:49–01:19:36 | full (`libJit.so` `3ae2153d…`), 15 items, 24,286 channel operations | 15/15 complete, 15/15 three-point checks, 15/15 SHA-256 matches; state unchanged; cleanup complete |

## 3. Results

### 3.1 Process and memory [C]

The worker's `hello`: `Linux 3.0.27_nl-rt106+ #1 SMP PREEMPT RT … armv7l`, `MemTotal 112512 kB`,
`MemFree 1224 kB`, `Cached 45560 kB`, uid 0. The process inventory taken by the worker lists 248 entries,
among them `im.elf` (pid 163, 807 mapping lines) and the worker's `/bin/busybox sh` (pid 778). Free memory
is small, so a RAM kit on this body should keep its tmpfs and processes small.

### 3.2 Updater identity [C]

| partition | camera partition SHA-256 | partition bytes | updater image bytes | updater image SHA-256 | tail |
| --- | --- | ---: | ---: | --- | --- |
| `nflasha3` | `941b968f87103bfee515c95a84f7ae197fecd5961bb7f14a7c90f2626530e99b` | 50,331,648 | 31,493,120 | `77a924e1da8d06567b7769e84017f12706792264244c21d7ebeae28f1968d471` | all `0x00` |
| `nflasha5` | `4b4a0b9e88f5444c9df2e5d44e465b4af35ffa66e3ffa022903bfbe647caa84b` | 62,914,560 | 31,448,352 | `112e5efe2845df2861b3b1dbae6ce84f7e2b5cf2098115b4cb511aa96b60a325` | all `0x00` |
| `nflasha7` | `e9f78c078422deaf037b4cd223023cea43aeec78be207ca41e3954092561f571` | 8,388,608 | 5,123,072 | `ab13f8c5c2e3e9b75ba45f71ca19c26e124a1f67c6c5b8411bff6affef2db3fb` | all `0x00` |
| `nflasha15` | `741d5d25a1c226bb9b3b2dfb344aa6fea8f827fc1feb848e6d74afeddf987577` | 314,572,800 | 217,267,200 | `f92837a9fd3819628b8eeb27c1be1af9bc9f338ca9e2053c0c4e45a2aedb322c` | all `0x00` |

The first `updater image bytes` of each camera partition equal the updater image; the rest is zero.

### 3.3 Reference layout against the live maps [C]

| check | result |
| --- | --- |
| libraries of the reference layout mapped in the camera's `im.elf` | 90/90 |
| same file (device and inode) | 90/90 |
| same segments (size, permissions, file offset relative to the base) | 90/90 |
| same anonymous mapping after the library | 63/90 |
| same absolute base | 0/90 (expected: the core relocates from `/proc/self/maps`, E0577/E0808) |
| libraries mapped only on the camera | 16 (USB and network services of the service-mode connection, e.g. `libusbcmd.so`, `libInfraPtpControl.so`, `libInfraMscServer.so`) |

The ELF bss of the 15 libraries whose last `PT_LOAD` has anonymous bss (from the updater files, which equal
the camera's `nflasha7`/`nflasha15`) starts right after the last file-backed segment and is covered by the
following anonymous mapping in both captures (15/15 each). `libObj.so`, `viewUnified2.so` and `libtestcmd.so`
(guard, core and shim) and `libSysDef.so` and `libbackup.so` have identical segments and anonymous mappings in
both captures; RearLcd60fps's single relocated word, `libbackup.so +0x1213` in `r-xp`, stays inside
`libbackup.so`. The 27 differing anonymous mappings are neighbours, not bss: for
example `libInfraHdmi.so` has none after it in QEMU and 200,704 bytes on the camera, and
`libInfraBluetooth.so` has 200,704 bytes in QEMU and none on the camera.

## 4. Assumptions, limits and failures

- [I] The constructor ran inside `im.elf`. E0808 places libJiritsu's `dlopen` in `im.elf`; this run saw the
  worker and a live `im.elf`, not the `dlopen` call itself. The worker's parent was not recorded.
- [C] Jiritsu `GET_FILE2` and `FILE_DELETE2` accept `../..` names outside the base on 4.04. This is how the
  host reached `/tmp_bt`; [I] the firmware's path builder does not filter `..`.
- [C] The only NAND effects of a session are those E0808 predicts for this route: `libJit.so` written to and
  deleted from `nflasha6` (vfat keeps its bytes in free clusters, including the embedded worker text), and the
  `/tmp/jiritsu` directory entry on `nflasha10` that libJiritsu creates and removes. The captured `nflasha6`
  therefore contains residue of this session.
- [C] Failure before this route: `tools/setup_usb_debugger.py --check-only` entered Senser and authenticated
  on this body, but `readFile('/etc/ld.so.preload')` returned Senser file-control error 128 (the tool only
  tolerates 130). With the host holding the mass-storage interface, the camera answered the debugger's
  vendor SCSI command with sense `0x5/0x20/0x00`: no native USB debugger is active, and ILCE-7M3 is not a
  qualified target in `src/a6400/targets/usb_debugger_compat.py`. No preload or module was written.
- On macOS, claiming the interface needs the camera's disks unmounted and root; Senser exits through
  `senserShellCommand`'s `stop` also when a step fails.
- One body, one host, one firmware version. The QEMU reference layout was captured without the USB service
  libraries; mods that hook those 16 libraries would need a camera-side layout.

## 5. Dependent implementation

- `tools/research/layout_bss_caps.py` (new) writes `<layout stem>.bss.json`: for each library of a reference
  layout, the anonymous bss bytes of its last `PT_LOAD`, `page_up(p_vaddr + p_memsz) - page_up(p_vaddr +
  p_filesz)`, and the ELF's SHA-256; the file is pinned to the layout's SHA-256, computed over LF line endings so
  a CRLF checkout (Windows) gives the same digest.
- `tools/native_camera/mlv2/reference_layout_ilce7m3.bss.json` (new): 90 libraries, 15 with anonymous bss,
  built from the 4.04 updater `nflasha7`/`nflasha15` trees (byte-identical to the camera, section 3.2).
  `libObj.so` (`1117453a…`, the E0808 hash) has 258,048 bytes.
- `tools/research/pack_mod_v2.py`: `read_layout` loads the sidecar when present (a sidecar for another layout is
  refused) and caps the anonymous extension at the library's own bss. In the ILCE-7M3 reference this removes
  520,192 bytes of foreign memory from 12 library ranges (`libInfraBluetooth.so` 200,704). `libObj.so`'s range,
  hook classification and RearLcd60fps's relocation are unchanged. Layouts without a sidecar (ILCE-6400,
  ILCE-6400A) behave as before. The core uses `ref_hi` only to classify hook targets, which are code.
- `tests/test_pack_mod_v2_bss_caps.py` (7 tests, including a CRLF copy of the layout).

## 6. Privacy

Not published: any partition image, the hashes of device-specific partitions, the process inventory, the
receipts, and anything from `/etc`, `/tmp`, `/setting` or `/android/data`. The owner's serial number was
searched for, as ASCII and UTF-16LE, in every captured file and was not found.

## 7. Next boundary

1. E0810's RAM kit (`ram_kit_ilce7m3.c`) through this transport, with per-command approval: guard install,
   the "Mods" tab, and the persistent-state lock on real hardware.
2. A camera-side reference layout that includes the service-mode libraries, if a mod needs them.
3. Real partition images for the parts QEMU only approximates (`nflasha4`, `nflasha16`, `nflasha18`, boot
   areas), local only.
