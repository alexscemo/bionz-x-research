# DFE output-path research map (Phase 0 output)

![DFE output-path progress](https://raw.githubusercontent.com/ivica00/bionz-x-research/status-assets/dfeout-status.svg)

This page is the **Phase 0 map** of a static mass-research project on the ILCE-6400
2.00 `av-cam.bin`. It covers the DFE sensor front-end and formatter output path:
formatter → `Ofmt_OutSgc`/`Ofmt_Mwrap` → `RdcW0`/AIF → IIF/MIF.

**Why:** a contributor's standalone bring-up locks the sensor link and moves the receive
counters, but the formatter latches `bof` and the armed RdcW0 stays busy with its write
pointer at the buffer base. Stock preview keeps `bof` clear and has an active Mwrap
output. The project aims to recover, from firmware alone, the **stock arming order**
(Mwrap enable, output routing, RdcW0 base/size/start) and the **meaning of the status
bits**. With those, the standalone path can be compared with stock without new
`/dev/mem` reads.

| Item | Value |
| --- | --- |
| Input (FW 2.00 updater) | `firmware/extracted_a6400/firmware.tar_unpacked/0700_part_image/dev/nflasha3_unpacked/av-cam.bin` |
| SHA-256 | `90d515cfec8b936f1ba9a69dcac462816b880297752a652474d67c4bba39125e` (`16,674,456` B, ORIL v4 at `0x635c6000`) |
| Depends on | `avcam_indexer` map of the same image (`artifacts/analysis/avcam-map/avcam_map.sqlite`): function extents, call edges, strings |
| Generated data | `artifacts/analysis/dfeout-map/` (`dfeout_map.sqlite`, `access-sites.jsonl`, `call-chains.jsonl`, `dfeout_index_report.json`) |
| Tracked shards | [`docs/dfeout-map/`](dfeout-map/README.md) |

## 1. Reproduce

```powershell
.\venv\Scripts\python.exe -m tools.research.dfeout_indexer build `
    firmware\extracted_a6400\firmware.tar_unpacked\0700_part_image\dev\nflasha3_unpacked\av-cam.bin `
    --avcam-db artifacts\analysis\avcam-map\avcam_map.sqlite `
    --out artifacts\analysis\dfeout-map --map-out docs\dfeout-map
.\venv\Scripts\python.exe -m tools.research.dfeout_dashboard --check --out docs/dfeout-map
.\venv\Scripts\python.exe -m tools.research.render_dfeout_status --write
```

The scan covers all 58,144 candidate functions (3.02 M Thumb-2 instructions, 274,951
literal-pool halfwords skipped, 5 extents truncated at 16 KiB) in about one minute. The
build refuses an image whose SHA-256 differs from the avcam map's.

## 2. Method (`tools/research/dfeout_scan.py`)

The scan runs a bounded intra-function constant propagation over each extent. Constants
come from literal pools, `MOVW`/`MOVT`, `MOV`/`MVN` immediates, and
`ADD`/`SUB`/`ORR`/`BIC`/`AND`/`EOR`/`LSL`/`LSR` with an immediate. Calls clobber
`r0..r3`, `r12` and `lr`. At a join, only single-assignment registers and spill slots
keep their value. The scan records every load or store whose base resolves into one of
the 29 target pages or the register windows (below), with width, direction and the
stored constant. It also records a
target-page constant that only reaches a callee argument or an object field (`base`).
These sites are **static candidates (LOCATED leads)**, not runtime proof.

**Object-base origins (Phase 1, `tools/research/dfeout_objbase.py`).** Two more origins
cover registers the literal scan cannot see:

- `objbase-replay`: each class declared in `dfeout_objbase.CLASSES` (now `Ofmt_OutSgc`
  and `Ofmt_Mwrap`, see [E8100](evidence/8100-dfeout-o2b-outsgc-mwrap-object-base-census.md),
  and `TrsSgc`, see [E8102](evidence/8102-dfeout-o2b-trssgc-object-base-census.md))
  is constructed with its original constructor, and its declared methods run on the
  original bytes in Unicorn. Accesses to target pages and register windows are recorded
  per method and per instance. Each method runs with MMIO reading all zeros and all ones,
  and a written value is kept only if both runs agree. Values that come from a call's
  fixture arguments (the `TrsSgc` size setters and slot [4]) are never kept. The logger,
  the `liro.ko` lock/unlock stubs and the Mwrap pre-check are intercepted; the build
  report lists every interception and every call that did not return.
- `objbase-script`: the per-drive-mode header records come from replaying the
  original lookup `0x637899bc` for drive IDs 0..255 (13 headers,
  [E8101](evidence/8101-dfeout-drive-mode-header-lookup-and-script-players.md)). Scripts
  in the replay-verified header slots (`+0x08`/`+0x0c` `Ifmt_LnkSgc`, `+0x18`/`+0x1c`
  `Img_imgSgc`, `+0x38`/`+0x3c`/`+0x44` `Ofmt_Mwrap`) become `write` sites of the player
  `0x63789740`. Other pointer-referenced scripts on target pages are only counted
  (`objbase.script_leads` in `dfeout_index_report.json`). Today these are 30 on
  `0xFC0A1000` (mostly the unverified `+0x00` slot) and 3 on `0xFC099000` (`+0x54`).

**Register windows (`dfeout_domains.REGISTER_WINDOWS`).** A window is a register block
smaller than a page with its own owning domain. It is a target range even on a page that
is not a target page, and it overrides the page's domain for the addresses it covers.
It does not add to the `pages` metric. The only windows are the three `TrsSgc` blocks
`0xFC0A1500`, `0xFC0A2500` and `0xFC0AB500` `+0x00..+0x2C`, all `O2B`
([E8102](evidence/8102-dfeout-o2b-trssgc-object-base-census.md) addendum explains the
choice). An accessor function's domain is the majority over the distinct registers it
touches.

## 3. Measured Phase 0 profile

| Metric | Weight | Denominator | Notes |
| --- | ---: | ---: | --- |
| Research contracts | 20% | **21** | The questions the project must answer (`dfeout_domains.CONTRACTS`) |
| Target MMIO pages | 10% | **29** | DfeTop, VIC, mailbox, SRAM, DrvSGC, SyncSeq, P2S, SLVS-EC, Ifmt, DFE setters, Ofmt, Mwrap, TrsSgc, RdcW0/AIF, IIF/MIF |
| Register sites | 30% | **545** | Distinct addresses read or written: 319 literal-resolved (357 reads, 127 writes) plus 226 object-base only (144 `O1B`, 80 `O2B`, 2 `O1A`; `0xFC0A0000`/`0xFC0A0004` are also literal-resolved) |
| Accessor functions | 25% | **66** | Scan derefs + base holders, unioned with avcam E4000 MMIO refs (43), plus 22 object-base methods and the script player |
| DFE-path strings | 15% | **477** | Keyword-matched strings (address + keyword only in shards) |

| Domain | Contracts | Pages | Registers | Functions | Strings |
| --- | ---: | ---: | ---: | ---: | ---: |
| `O1A` DfeTop IRQ router, mailbox & status bits | 3 | 5 | 44 | 6 | 157 |
| `O1B` Sensor timing: DrvSGC, SyncSeq & P2S | 3 | 5 | 168 | 5 | 39 |
| `O1C` Receiver: SLVS-EC & Ifmt framing | 2 | 2 | 73 | 4 | 78 |
| `O2A` Formatter core & Ofmt_OfSgc | 2 | 6 | 168 | 5 | 23 |
| `O2B` Formatter output: Ofmt_OutSgc, Mwrap & TrsSgc | 3 | 2 | 80 | 25 | 13 |
| `O2C` RdcW0 & AIF RAW DMA writers | 3 | 5 | **0** | 5 | 97 |
| `O2D` IIF/MIF handoff into the ISP | 2 | 4 | 12 | 16 | 10 |
| `O2E` Stock preview arming sequence | 3 | 0 | 0 | 0 | 60 |
| `O9R` Residue | 0 | 0 | 0 | 0 | 0 |

**Correction (2026-11-30): 44 → 43 accessor functions.** The first Phase 0 shards
listed `0x637a5c48` (396 B) in O2D with origin `avcam-mmio-ref` only, page `0xF3123000`
(MIF1), and no scan reads, writes or bases. [E5000](evidence/5000-avcam-s2c-mif-pages-and-isp-contracts.md)
already proved that this `mmio_ref` row, `(0x637a5c48, 0xf312301b)`, is a literal-pool
misdecode: it points at the `add.w r0, r4, #0x26c00` + `blx #0x63ab8098` pair at
`0x637a5df4` in the next function, `0x637a5dd4`. E5000 also names the four functions that
do access `0xF3123000..0xF3123FFF`.

An independent rebuild agrees with E5000. With `avcam_indexer index` at `75bd1751` on
this image, `mmio_ref` has no row for `0x637a5c48`. Capstone Thumb disassembly shows that
the PC-relative load which reaches `0x637a5df4` is the halfword at `0x637a5dc0`
(`ldr r6, [pc, #0x30]`). That halfword lies inside `0x637a5c48`'s own literal pool
(`0x637a5dbc..0x637a5dd3`, read by the function's six real `ldr` instructions), so it is
the pool word `0x00a44e0c` decoded as code.

The entry was removed, and O2D went from 17 to 16 functions. The other four
denominators and all per-domain contract, page, register and string counts are
unchanged. E5007 lists `0x637a5c48` as a CamPig/IIF/MIF helper. That classification is
separate from this register-accessor census and is not changed here.

### Phase 0 observations (static, ILCE-6400 2.00)

- **Mwrap and RdcW0 are only reached through object-held bases.** O2B and O2C have no
  literal-resolved register site. The `0xFC0A7000` bases appear only as constants
  stored by two short functions, `0x63780ac0` and `0x63785d98` (64 and 68 B). Those are
  constructor-like base holders for `Ofmt_OutSgc`/`Ofmt_Mwrap`. The Aif-1..4 bases
  (`0xFC098000`, `0xFC02B000`, `0xFC0A9000`, `0xFC0AC000`) come from `0x637801cc` (the
  E4003 Aif type 3/4 constructor) and `0x63780bd8..0x63780dc8`. Every register write
  happens in vtable methods that load the base from `this`. Phase 0 cannot see those
  writes.
- **No literal reference reaches `0xFC0E1000` (standalone RdcW0 `0xFC0E1100`),
  `0xFC0A1000` (DrvSGC0), `0xFC0AF000` or the P2S pages `0xFC088000/0xFC089000`.** Their
  bases are computed or table-held. This matches E4003, where `0xFC002000` reaches
  `0xFC0AF004..` through `Ofmt_OfSgc`.
- The literal-resolved bulk sits in the DFE register dumpers (`0x63951742`,
  `0x63951bf6`: 276 reads over `0xFC0A3000..0xFC0A6000`) and in the SLVS-EC
  setter/dumper (`0x6378a462`: 48 writes, `0x6377ddfa`: 40 reads). The DfeTop/VIC setup
  is `0x63780ed4`, `0x63782130` and `0x63780910` (19 VIC writes). SyncSeq is set up by
  `0x63786fd0`, with 21 writes.
- Direct-`BL` call chains reach a live-view/mode string from only one accessor
  (IIF accessor `0x63756bc8` ← `0x63758988`, depth 2). The arming sequence is dispatched through
  vtables and message queues, so O2E needs indirect-call resolution
  (`avcam_indirect`, vtable slots) rather than a plain call graph.

## 4. Deep research required per area (next phases)

1. **Phase 1, object-base resolution (O2B, O2C first).** For each base holder
   (`0x63780ac0`, `0x63785d98`, `0x637801cc`, `0x63780bd8..0x63780dc8`, `0x63787264`),
   find the object field that receives the base. Then find the vtable methods of the same
   class (`.rodata` vtables, see E4003 vtable `0x644fac30`) that load the field, and
   re-run the scan with `this->field` seeded. Expected result: the Mwrap/OutSgc/RdcW0
   register sites, which become the denominators for `mwrap-enable-sequence`,
   `outsgc-routing` and `rdcw0-arm-sequence`.
   - **O2B done for `Ofmt_OutSgc` and `Ofmt_Mwrap` ([E8100](evidence/8100-dfeout-o2b-outsgc-mwrap-object-base-census.md)).**
     Both keep the base at `this+4`. Replays of every vtable method give the register
     contract. Mwrap start writes DfeTop `0xFC0A0200 = 1 << (4 + id)` and then `+0x00`
     (sub 0) or `+0x04` (sub 1). Stop `0x63785ddc` writes `+0x00 = 0`, polls the status
     bit and clears `0xFC0A0204` only when the per-instance start count reaches 0.
     Per-mode configuration comes from twelve 25-write register scripts played by
     `0x63789740` (five match ZV-E10 movie scripts). The indexer now emits these sites
     (object-base origins in §2): `O2B` has 50 registers and 16 functions, `O1A` gains
     `0xFC0A0200`/`0xFC0A0204`. `TrsSgc` (`0x63787264`) and O2C are still open.
   - **Header lookup ([E8101](evidence/8101-dfeout-drive-mode-header-lookup-and-script-players.md)).**
     `0x637899bc(_, drive)` returns the 13 per-mode header records. The `Ifmt_LnkSgc`
     (`+0x08`) and `Img_imgSgc` (`+0x18`) header scripts add 144 registers on
     `0xFC0A1000` (`O1B` by page). The Mwrap script is at `+0x38` (sub 0). The `+0x00`
     and `+0x54` (sync) slot players are not verified yet.
   - **`TrsSgc` ([E8102](evidence/8102-dfeout-o2b-trssgc-object-base-census.md)).**
     `0xFC00A000` is only the id 2 *bias*: the constructor `0x63787264` stores
     `0xFC000000`/`0xFC001000`/`0xFC00A000` and every helper adds `0xA1500`, so the
     registers are `0xFC0A1500`, `0xFC0A2500` and `0xFC0AB500` `+0x00..+0x2C`. Start/stop
     gate `0xFC021024` bits 8..10 and DfeTop bits `0x0A`/`0x0B`/`0x17`. The constructor is
     `SPEC_READY`; the page is `DECOMPILED`. `dfeout_objbase.CLASSES` now has a `TrsSgc`
     entry, so the 30 registers (10 offsets per id) and 10 methods are `O2B`
     denominators, `LOCATED` with E8102 (register windows, §2). `O2B` has 80 registers and
     25 functions; overall maturity 6.48 % → 7.31 %.
2. **Status bits (`formatter-bof-semantics`, `dfetop-isr-source-map`).** Decode the
   17-code DFE top ISR `0x6377dc08` and the dumpers `0x63951742`/`0x63951bf6`. For each
   bit, record where it is read and which source it clears, and which strings name it
   (157 O1A strings).
3. **Per-mode tables (`drvsgc-window-per-mode`, `slvsec-link-window`,
   `ofmt-ofsgc-timing`).** Find the `.rodata` tables the setters index by drive mode
   (NLR LUT `0xFC0A1B80..BE0`, SLVS-EC window, OfSgc `0xFC0AF004..0xFC0AF64C`) and
   diff them across the 13 bodies (`signature_scanner`).
4. **Arming order (O2E).** Resolve the live-view/mode-change roots through
   `service-roots.tsv`, the command table and vtables down to the O1/O2 writers. Emit a
   golden ordered write script per drive mode and the `standalone-diff-checklist`.
5. **Replay.** Promote items to `SPEC_READY` only with original-code Unicorn replays
   (`stub_hits == []`, same harness as E4006).

## 5. Discord status

`.github/workflows/update-dfeout-discord-status.yml` follows the avcam/libmpr/libobj
pattern. It validates the shards, renders `dfeout-status.svg`, publishes it to
`status-assets`, converts it to PNG and posts or edits the Discord message. It uses the
secrets `DFEOUT_DISCORD_WEBHOOK_URL` and `DFEOUT_DISCORD_MESSAGE_ID`.
