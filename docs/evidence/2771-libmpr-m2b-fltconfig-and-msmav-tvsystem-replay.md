# E2771 — Linked Unicorn replay of `libmpr.so` M2B `DubPlayRecToMp4::GetFilterConfigParam` and `MsmAvi::Set{Xavc,Mp4}TvSystem`

Date: 2026-12-07
Scope: Offline disassembly and 0-stub linked Unicorn execution of three `M2B` (`docs/libmpr-map/shards/M2B_xavcs_mp4_muxer.json`) exports from the ILCE-6400 physical camera `libmpr.so` linked against `libc-2.11.2.so` and `libpthread-2.11.2.so`. No camera, USB, Wi-Fi, SD card, service mode, `/dev/mem`, or hardware access.

## 1. Inputs and Identities

| Input | Size (B) | SHA-256 | Load Base |
| --- | ---: | --- | --- |
| `libmpr.so` (captured ILCE-6400 `nflasha15`) | 12,665,872 | `bb31351cbd546d88e8ff9bef006db75bd1dabfe3d2f67f359f04155cff9ab8af` | `0x02000000` |
| `libc-2.11.2.so` (`nflasha7/lib`) | 984,292 | `2b294f4c256aebb2746cacddefc39c33c448a0d7f18c2813daa54109c445b910` | `0x11200000` |
| `libpthread-2.11.2.so` (`nflasha7/lib`) | 67,996 | `1b7d3584ae296dafa91c5c61c782299b4b0998452d1d4452a5c58dc5168de87d` | `0x10800000` |
| Linux ARM kuser helper page (`__kernel_cmpxchg` `0xffff0fc0`, `__kernel_get_tls` `0xffff0fe0`) | 4,096 | — | `0xffff0000` |

Tools: `pyelftools 0.33`, `capstone 5.0.9`, `unicorn 2.1.4`, `tests/test_libmpr_m2b_contracts.py`.

## 2. Exported Contracts (OBSERVED + UNICORN_VERIFIED, 0 stubs)

### 2.1 `DubPlayRecToMp4::GetFilterConfigParam` + `FltConfig::GetFilterConfigParam`

| Symbol | Captured VA | Updater VA (`40a86215...`) | Size (B) |
| --- | --- | --- | ---: |
| `_ZN15DubPlayRecToMp420GetFilterConfigParamEN9FltConfig14DefinitionTypeEN3MPR10DeviceTypeEmbmPNS0_10MovieWriteE` | `0x00384fdd` (Thumb) | `0x00386404` | 56 |
| Internal callee `FltConfig::GetFilterConfigParam` | `0x00374c04` (Thumb) | — | 182 |

Observed behavior:
1. `DubPlayRecToMp4::GetFilterConfigParam(this, def_type, dev_type, size_arg, use_kb, kb_val, out_movie_write)` maps `dev_type` (`r2`) in `1..6` through the 6-word `.rodata` table at `0x009adf04` (`(0, 1, 2, 4, 2, 3)`), and falls back to slot `2` for any other `dev_type`.
2. If `use_kb == 0`, it passes `0x100000` as the `FltConfig` threshold argument; otherwise `kb_val << 10`.
3. It tail-calls `FltConfig::GetFilterConfigParam(def_type, slot, size_arg, threshold, out_movie_write)` (`0x00374c04`).
4. `FltConfig::GetFilterConfigParam` calls `libc.so.6!memset(out_movie_write, 0, 0x24)`, copies the 24-byte template at `0x00c0a58c + def_type * 0x78 + slot * 0x18`, and populates the remaining fields of the 36-byte (`0x24`) `FltConfig::MovieWrite` struct:
   - `slot == 0`: `[+0x08] = size_arg - 0x500000`, `[+0x18] = 0`, `[+0x19] = 0`, `[+0x1c] = 0`, `[+0x20] = 0`, `[+0x21] = 0`.
   - `slot == 1`: `[+0x0c] = size_arg`, `[+0x10] = (def_type == 2) ? 0x400000 : size_arg`, `[+0x18] = 1`, `[+0x19] = 0`, `[+0x1c] = 0`, `[+0x20] = 1`, `[+0x21] = 1`.
   - `slot in {2, 3, 4}`: `[+0x0c] = threshold`, `[+0x10] = (def_type == 2) ? 0x400000 : size_arg`, `[+0x14] = threshold`, `[+0x18] = 1`, `[+0x19] = 0`, `[+0x1c] = 0`, `[+0x20] = 1`, `[+0x21] = 1`.

Replayed in Unicorn across `def_type in {0, 1, 2}` and `dev_type in {1..7}` with `use_kb in {0, 1}` against real `libc-2.11.2.so!memset` (`0` stubs); all outputs match the decoded contract.

### 2.2 `MsmAvi::SetXavcTvSystem` and `MsmAvi::SetMp4TvSystem`

| Symbol | Captured VA | Updater VA (`40a86215...`) | Size (B) | Field Offset |
| --- | --- | --- | ---: | ---: |
| `_ZN6MsmAvi15SetXavcTvSystemEN3MPR8TvSystemE` | `0x00897ae9` (Thumb) | `0x008a6f68` | 32 | `this + 0x60` |
| `_ZN6MsmAvi14SetMp4TvSystemEN3MPR8TvSystemE` | `0x00897b29` (Thumb) | `0x008a6fa8` | 32 | `this + 0x58` |

Observed behavior:
1. Both methods compute `r5 = this + 0x0c` (mutex wrapper object) and call `0x00252b2c`, which increments `r0` by `4` (`this + 0x10`, `pthread_mutex_t`) and tail-calls `libpthread.so.0!pthread_mutex_lock`.
2. `SetXavcTvSystem` stores `tv_system` (`r1`) at `this + 0x60`; `SetMp4TvSystem` stores `tv_system` (`r1`) at `this + 0x58`.
3. Both restore registers and tail-call `0x00252b3a`, which increments `r0` by `4` (`this + 0x10`) and tail-calls `libpthread.so.0!pthread_mutex_unlock`.

Replayed in Unicorn with `libpthread-2.11.2.so!pthread_mutex_init` initializing `this + 0x10` (`rc = 0`), then executing `SetXavcTvSystem(obj, 0x12345678)` and `SetMp4TvSystem(obj, 0x9abcdef0)` (`rc = 0` for both, `0` stubs). Verified `*(u32*)(obj + 0x58) == 0x9abcdef0`, `*(u32*)(obj + 0x60) == 0x12345678`, and clean unlocked mutex state.

## 3. Shard Promotion

In `docs/libmpr-map/shards/M2B_xavcs_mp4_muxer.json`:
- Promoted exports `DubPlayRecToMp4::GetFilterConfigParam`, `MsmAvi::SetXavcTvSystem`, and `MsmAvi::SetMp4TvSystem` from `LOCATED` to `SPEC_READY` (evidence `["E2771"]`).
- Updated `M2B` `functions` counts: `located: 5 -> 2`, `spec_ready: 4 -> 7`.
