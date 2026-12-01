# E4031 — Shard S2A `CDIAG`: the untagged `[CDIAG]` site ledger and consumer contracts on `dd8f8d0c`

- **Date:** 2026-11-30
- **Status:** `verified` (offline static derivation from the pinned image; no replay)
- **Slot:** Shard `S2A` (`docs/avcam-map/shards/S2A_mode_sequencer.json`), item `CDIAG` (state stays `DECOMPILED`)
- **Artifacts:** `docs/avcam-map/cdiag-untagged-site-ledger.jsonl` (53 rows),
  `docs/avcam-map/cdiag-untagged-consumers.jsonl` (6 contracts)

Both ledgers are new files; they are not listed in `docs/avcam-map/README.md` (that file is shared with other open
PRs), so this record is their index. The site ledger is sorted by `ldr_va`; the consumer ledger by `function`.

## 1. Inputs and identities

| Artifact | Value |
| --- | --- |
| `av-cam.bin` | `artifacts/qemu-a6400/inputs-a/av-cam.bin` |
| SHA-256 | `dd8f8d0cc74ad4b70100e5728cf8b159b5155e7fb50eaf1147b99c9054740209` |
| Size | `16,803,048` bytes |
| ORIL base | `0x635c6000` (VA − base = file offset) |
| Index | `loop/scratch/avcam-map/avcam_map.sqlite` (`meta.image_sha256` = the same SHA-256) |
| PIC pair index | `loop/scratch/avcam-map/avdis-pairs-dd8f8d0cc74a.sqlite` (109,599 `LDR`+`ADD pc` pairs) |
| Disassembler | capstone 5.0.7, Thumb |
| Predecessor | E4026 (`cdiag-site-ledger.jsonl` 49 rows / 39 strings, `cdiag-consumers.jsonl` 29 contracts, `cdiag-untagged-census.jsonl` 46 rows / 33 strings) |

## 2. Method

1. **Containment census.** Every `LDR`+`ADD pc` pair in the pair index whose resolved target text contains the
   substring `[CDIAG]` was enumerated (not only strings whose first bracket token is `[CDIAG]`): **74 distinct
   formats / 102 sites**. Of those, 49 sites / 39 strings are the E4026 tagged ledger, 46 sites / 33 strings the
   E4026 untagged census, and 7 sites / 2 strings belong to neither: the two `[ERR][CDIAG]`-prefixed formats
   `0x63f70e93` `[ERR][CDIAG][CTRLIF]NOT SUPPORTED -- COMMAND ID [0x%08X] [%s]` and `0x63f71043`
   `[ERR][CDIAG][CTRLIF]NOT SUPPORTED(SENS_SET_DATA) -- MODE ID [0x%08X] [%s]`, which an `[ERR]` first token hid from
   both earlier selectors. The committed ledger therefore carries 53 rows (46 census + 7), and the whole `[CDIAG]`
   containment surface is now attributed: 49 + 53 = 102 sites, 39 + 35 = 74 formats.
2. **Per-site re-derivation.** For each row the `LDR` immediate/pool word was read from the image, the following
   same-register `ADD Rd,pc` resolved with `pc = ADD+4`, and the result compared with the exact string start and the
   `text` bytes. All 53 targets reproduce independently of the pair index. Every text is NUL-terminated and ends in
   `0x0a`; the map DB has no `string` row at the VA and no same-text row, because
   `tools/research/avcam_image.py` `extract_strings` accepts only bytes `0x20..0x7e` and therefore rejects the whole
   run. That is the extractor defect this slice measures (the same defect E4015 found for `[ADF][DBGCMD]`).
3. **Consumer read.** Each of the 16 functions was read in full in the disassembly (the decompiler only as a reading
   aid): true entry, body end and literal pool, the controlling conditional branch of every site, the last writer of
   `r0..r3`, the `[sp+off]` varargs, the transfer kind and its terminal. Six functions had no contract in
   `cdiag-consumers.jsonl` and are contracted here; the other ten reference their E4026 contract from `notes` rather
   than repeating it.
4. **Sink.** All 53 transfers are `bl` to `0x63c26e94`, the 8-byte discard stub (`push {r0-r3}; movs r0,#0;
   add sp,#0x10; bx lr`, bytes `0f b4 00 20 04 b0 70 47`). Every format and every operand is evaluated and then
   dropped: this build has no in-image CDIAG log backend, so all 35 texts are compiled out.

## 3. Ledger shape

Bands follow the E4026 convention plus two new ones that the census did not need:

| Band | Rows | Formats | Functions |
| --- | --- | --- | --- |
| `core-ops` | 7 | 3 | `0x63a0ee68`, `0x63a0ef6c`, `0x63a0f0f4`, `0x63a0f248`, `0x63a0f390` |
| `ctrlif` | 31 | 18 | `0x63a0f6d8`, `0x63a0f89c`, `0x63a0fa74` |
| `jpegdec` | 6 | 5 | `0x63a0fd28`, `0x63a0fde4`, `0x63a0fe2c`, `0x63a0fe80`, `0x63a0ffc4` |
| `jpegenc` | 2 | 2 | `0x63a10220` |
| `task` | 1 | 1 | `0x63a1089c` |
| `cmpdata` | 6 | 6 | `0x63a1093c` |

Rows record `transfer_kind` `bl` and `transfer_target` `0x63c26e94` everywhere; the shared `bl` is reached through
short `b`/fall-through hops at `0x63a0f9b2`, `0x63a0fa0c`, `0x63a0fa1c`, `0x63a0fb02`, `0x63a0fb7a`, `0x63a0fbe4`.

## 4. Consumer contracts (6 new)

- `0x63a0f6d8` `JpegDiag::CdCtrlIf::ExecCmd(MSG_SENS_COMMAND*)`, 236 B: receive-side handler, logs the full
  cmd/mode/func/prm line, then tail-dispatches cmd 2/3/0x11 to `0x63a0f248`/`0x63a0f0f4`/`0x63a0ef6c`; every other
  command logs `NOT SUPPORTED -- COMMAND ID` and returns 1.
- `0x63a0fa74` `JpegDiag::CdCtrlIf::ExecSensComp(__uint32_t, OsalResponsePacket*, __uint32_t)`, 476 B: completion
  side of the same pair; switches cmd 1/2/3/0x11/0x12/0x21/0x22/0x32/0x33/0x41 and, for 0x21/0x22, the mode, calling
  the `CdCtrlCore` `SetComp*` composers to overwrite the reply block; the 15 log lines are all untagged.
- `0x63a0fe2c` (84 B) and `0x63a10220` (84 B): the decoder/encoder `CmpData` diagnostic front-ends; both clear a
  0x10-byte stack `CMPDATA`, fill it from the `DIAGINFO` block (`CdCtrlCore+0x168` decoder, `+8` encoder), call
  `CdUtilCmpData::CompareByteData` and return its code (0 identical, 2 NULL, 0xf size differ, 0x10 byte differ).
- `0x63a1089c` (36 B): `[CDIAG][TSK]act_tsk`, the `JpegDiag::CdTskCore` task start (RTTI `N8JpegDiag9CdTskCoreE`); it
  resolves the TSK-core singleton twice, calls the `bx lr` no-op `0x63d7ab7c`, abandons its frame and tail-branches
  into the noreturn dataflow message loop `0x63a1080c`.
- `0x63a1093c` (404 B): `JpegDiag::CdUtilCmpData::CompareByteData(const CMPDATA*)`; NULL/src/dst/size checks then a
  byte-wise compare, returning 0/2/0xf/0x10 and logging the first differing byte.

## 5. Entry and extent corrections

The Phase-0 function table is wrong on five of the 16 functions (and on the parent row of one of them);
the ledger carries the corrected values:

| Function | Index | True | Correction |
| --- | --- | --- | --- |
| `0x63a0f390` | 764 B | **716 B** | body ends at the `nop` `0x63a0f5fe`; pool `0x63a0f600..0x63a0f65b` (23 words, 92 B); the row also swallowed the two 16-B vptr helpers `0x63a0f65c`/`0x63a0f674` |
| `0x63a0fa74` | 482 B | **476 B** | body ends `pop.w 0x63a0fbea` + `nop` `0x63a0fbee`; pool `0x63a0fbf0..0x63a0fc4f`; the next function starts at `0x63a0fc50` |
| `0x63a0ffc4` | 134 B | **128 B** | last pool word `0x63a10040`; `0x63a10044` is the true entry of the next function (its table row `0x63a1004a` is that entry +6) |
| `0x63a1089c` | row `0x63a1089e`, 82 B | **entry `0x63a1089c`, 36 B** | the `ldr r0,[pc,#0x1c]` at `0x63a1089c` is hoisted before the `push`; the row swallowed the untabled 24-B thunks `0x63a108c0`/`0x63a108d8`; the parent `0x63a1080c` row spans 144 B, not 146 (Ghidra decodes its body to `0x63a10881`; an orphan 18-B block follows before the pool) |
| `0x63a1093c` | 434 B | **404 B** | 18 pool words end at `0x63a10ad0`; the true next entry is `0x63a10ae8` (the index end `0x63a10aee` is its push, +6) |

`0x63a0f89c` is listed because the convention was made explicit: 472 B = body to `pop.w 0x63a0fa26` (398 B) + `nop`
`0x63a0fa2a` + pool `0x63a0fa2c..0x63a0fa73`; the index size is already right.

## 6. Verification

- Every row: the `ldr`/`add` pair exists in the pair index, the target equals `string_va`, the text matches the bytes,
  the site lies inside `[fn_va, fn_va+fn_size)`, and the image SHA-256 is named.
- Two independent checks of completeness: the containment census (74 formats / 102 sites) and a per-function sweep of
  the 16 bodies. No `[CDIAG]`-containing `LDR`+`ADD` pair is left unattributed.
- `python3 loop/tools/avcam.py verify`: 0 FAIL, 0 WARN on the shipped tree.
- `python3 loop/tools/avcam.py checks`: 3/4; the only failure is the pre-existing local `E0219` check on the
  untracked `AGENTS.md` (it fails identically on `origin/main` `4bc38966`), not this change.
- `tests/test_avcam_s2a_cdiag_untagged_ledger.py`: row counts, census coverage, the 7 extras, unique sites, the
  sink/transfer invariant, the extent corrections and the 102/74 completeness arithmetic.

## 7. Open points

- `0x63a1089c` task registration: the only image occurrence of the entry is the data word `0x63a1089d` at `0x64529588`
  (an OSAL task descriptor); REA finds no code xref and no reader of the descriptor word.
- How the `CdCtrlIf` dispatch chain is entered: the sole in-image reference to `0x63a0f6d8` is a tail `B.W` at
  `0x63a1071a`; the registrar of `0x63d7ab54` (top of the receive chain) is outside the image.
- Method identities of `0x63a0fe2c`, `0x63a10220`, `0x63a1089c` (no in-body method string; class RTTI only for the
  last one).
- The live CDIAG log backend is absent from this build, so the destination of a shipped-camera CDIAG report cannot be
  decided statically here.
