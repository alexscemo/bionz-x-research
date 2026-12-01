# DFE output-path research progress

- image `av-cam.bin` (`16,674,456` B)
- sha256 `90d515cfec8b936f1ba9a69dcac462816b880297752a652474d67c4bba39125e`

**Overall maturity: 7.31 %**

| Metric | Weight | Maturity | Denominator |
| --- | ---: | ---: | ---: |
| Research contracts | 20% | 3.57 % | 21 |
| Target MMIO pages | 10% | 4.14 % | 29 |
| Register sites | 30% | 10.37 % | 545 |
| Accessor functions | 25% | 12.05 % | 66 |
| DFE-path strings | 15% | 0.42 % | 477 |

## Domains

| Domain | Phase | Contracts | Pages | Registers | Functions | Strings | Maturity |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| O1A DfeTop IRQ router, mailbox & status bits | 1 | 3 | 5 | 44 | 6 | 157 | 0.23 % |
| O1B Sensor timing: DrvSGC, SyncSeq & P2S | 1 | 3 | 5 | 168 | 5 | 39 | 16.48 % |
| O1C Receiver: SLVS-EC & Ifmt framing | 1 | 2 | 2 | 73 | 4 | 78 | 0.00 % |
| O2A Formatter core & Ofmt_OfSgc | 2 | 2 | 6 | 168 | 5 | 23 | 0.00 % |
| O2B Formatter output: Ofmt_OutSgc, Mwrap & TrsSgc | 2 | 3 | 2 | 80 | 25 | 13 | 25.73 % |
| O2C RdcW0 & AIF RAW DMA writers | 2 | 3 | 5 | 0 | 5 | 97 | 0.00 % |
| O2D IIF/MIF handoff into the ISP | 2 | 2 | 4 | 12 | 16 | 10 | 0.00 % |
| O2E Stock preview arming sequence | 2 | 3 | 0 | 0 | 0 | 60 | 0.00 % |
| O9R Residue: unattributed DFE-path items | 2 | 0 | 0 | 0 | 0 | 0 | 0.00 % |
