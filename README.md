# NEWAX 0.13 (beta)

**Nvidia kEpler/maxWell/pAscal fiX** — Advanced VESA VBE TSR for DOS

## Overview

NEWAX is a DOS TSR (Terminate and Stay Resident) that restores **fully functional VESA VBE support** on Nvidia GPUs from the **Kepler, Maxwell and Pascal** generations, where the VBIOS provides incomplete or broken implementations of key VESA functions.

Starting with version **0.10**, NEWAX is no longer a simple patch:
it is a **complete re-implementation** of the VESA functions responsible for:

- **4F06h — Logical Scanline Length**
- **4F07h — Display Start Address / Panning**

NEWAX programs the VGA and Nvidia extended CRTC registers directly, bypassing the VBIOS entirely and restoring correct VESA behavior for DOS games, demos and applications.

---

## Official Vogons Thread

Development, discussion, technical details and community testing:

👉 **<https://www.vogons.org/viewtopic.php?t=113512>**

If you own an Nvidia GPU, **your test results are extremely valuable**.

---

## Call for Beta Testers

NEWAX relies on undocumented Nvidia hardware behavior.
Although it has been tested on several GPUs, **more testers are needed** across:

- different Nvidia architectures (Kepler, Maxwell, Pascal)
- OEM and mobile variants
- secondary or non-primary GPUs
- systems with unusual PCI BIOS behavior
- emulators

If you own any Nvidia card from the **GeForce 600 series through Pascal (GTX 10xx)**,
please report your results in the Vogons thread.

---

## Background

Modern Nvidia VBIOS versions implement VESA functions incorrectly or not at all:

- **4F07h** is frequently a stub (`MOV AX,014Fh / RET`)
- **4F06h** is missing or broken on many cards
- BL=80h retrace logic is inverted, causing display flickering
- Page count is wrong
- 4F06h triggers INT 0 (divide error: the 16-bit division overflows) on cards with ≥256MB VRAM

NEWAX replaces these broken functions with **fully working implementations** based on
reverse-engineered Nvidia CRTC registers.

---

## Discovery

The Nvidia VBIOS unlock key **2469FDB9h**, which protects the extended CRTC registers
on most G80 and later cards, was **first documented publicly by the author of this
project**. The key is present in Nvidia VBIOS from the GeForce 7 series through at least
the Ampere generation; it is absent on G86 and some early G80-family cards. NEWAX does
not use the key: the unlock register sequence (CRTC 3Fh ← 57h) is enough on all supported
hardware. On pre-G80 cards (RIVA TNT through GeForce 7) the extended CRTC registers are
directly accessible without an unlock sequence.

---

## Version history

The changes of every version are listed in `CHANGELOG.TXT`.

---

## Reverse-engineered Nvidia CRTC Architecture

### G80 and later (GeForce 8 series through Ampere)

#### Lock / Unlock

| Operation | Register | Value |
| --------- | -------- | ----- |
| Unlock    | CRTC 3Fh | 57h   |
| Lock      | CRTC 3Fh | 08h   |

Extended CRTC registers are **read-only until unlocked**.
The unlock key **2469FDB9h** is first documented publicly by the author of this project.

#### Start Address (30-bit)

| Bits  | Register       |
| ----- | -------------- |
| 0–7   | CRTC 0Dh       |
| 8–15  | CRTC 0Ch       |
| 16–23 | CRTC 35h       |
| 24–29 | CRTC 34h [5:0] |

#### Offset Register (16-bit)

| Bits  | Register                                    |
| ----- | ------------------------------------------- |
| 0–7   | CRTC 13h                                    |
| 8–15  | **CRTC 3Bh** *(first public documentation)* |

---

### Pre-G80 (RIVA TNT through GeForce 7 series)

No lock/unlock sequence required. Extended registers are always accessible.

#### Start Address

| Bits  | Register          |
| ----- | ----------------- |
| 0–7   | CRTC 0Dh          |
| 8–15  | CRTC 0Ch          |
| 16–20 | CRTC 19h [4:0]    |
| 21–24 | CRTC 2Dh [3:0]    |

#### Offset Register

| Bits  | Register       |
| ----- | -------------- |
| 0–7   | CRTC 13h       |
| 8–10  | CRTC 19h [7:5] |

---

## VESA Function Implementations

### 4F06h — Logical Scanline Length

Complete software implementation, no BIOS delegation:

- All four sub-functions: set by pixels, get, set by bytes, get maximum
- Planar, packed, and direct-color (15/16/24/32bpp) support
- Correct pitch calculation using **CRTC 13h + Nvidia CRTC 3Bh**
- Lengths are whole multiples of 8 pixels (16 pixels in planar modes). Requests are
  rounded **up** to the next supported length, as the VBE specification requires;
  the maximum (BL=03h) is rounded down and can always be set again with BL=00h
- VRAM-safe validation: scanline rejected if insufficient memory for the current
  vertical resolution (the four planes are accounted for in planar modes)
- Minimum scanline enforced: cannot be set below the mode's horizontal resolution
- Maximum length: 65535 bytes per scan line (VBE 16-bit limit), 8191 bytes per plane
  in planar modes
- BL=01h and BL=03h never change the current scanline length

### 4F07h — Display Start Address / Panning

Complete implementation of all sub-functions:

- **BL=00h** — set display start address
- **BL=01h** — get display start address
- **BL=02h** — schedule display start (alternate): byte offset in ECX, no retrace wait
- **BL=04h** — get scheduled display start status: CX=1 (the flip has taken place)
- **BL=80h** — set display start address during retrace (fixes inverted retrace logic)
- **BL=82h** — set display start during retrace (alternate): byte offset in ECX

Computes the full **30-bit** start address using Nvidia extended registers (34h/35h)
for bits 16–29. Supports smooth panning in all color depths. Optional forced
VSync-off via `/V` flag. Works reliably on all Kepler/Maxwell/Pascal GPUs.

### Additional Fixes

- **4F05h** — fixes VRAM boundary checks for cards with >4MB VRAM (a failure of the
  VBIOS is turned into a success when the bank is inside the video memory)
- **4F01h** — correct page count for the graphics memory models (planar ×4 correction);
  text, CGA and Hercules modes are returned as the VBIOS made them
- **4F02h** — tracks memory model, scanline size and resolution; clears the video pages
  of the mode on mode set (the number of pages that 4F01h reports, at most 32, one with
  `/1`), through the bank window, also when the mode is linear (a test made at
  installation checks that the window works with a linear mode open; if not, the
  mode is opened as banked, cleared and opened again as linear)
- **VBE version override** — toggle VESA 2.0 / 3.0 reporting (`/2`)
- **One-page mode** — forces NumberOfImagePages = 0 (`/1`)
- **Forced VRAM size** — override VBE TotalMemory reporting (`/M`)

---

## Usage

```
NEWAX.COM                    Install TSR
NEWAX.COM /U                 Uninstall from memory
NEWAX.COM /S                 Show current status
NEWAX.COM /F                 Force installation (bypass Nvidia detection)
NEWAX.COM /2                 Toggle VESA 2.0 / 3.0 reporting
NEWAX.COM /P                 Toggle VBE/PMI support
NEWAX.COM /1                 Toggle one-page mode
NEWAX.COM /V                 Toggle force VSync off
NEWAX.COM /M:<value>         Force VESA memory size (in KB, 256–262144)
```

Arguments `/2`, `/P`, `/1`, `/V` and `/M` can be combined with each other and used
both at install time and on an already-installed TSR.

### /F Flag

By default, NEWAX installs **only** when a primary Nvidia GPU is detected and the
hardware compatibility check (`Detect_Supported_Nvidia`) passes. Use `/F` to bypass
these checks when:

- the GPU is Nvidia but detection fails (unusual PCI BIOS, OEM variant)
- the GPU is not primary
- testing on a non-Nvidia system or emulator

The test of the original 4F06h and 4F07h functions is only informational (it is shown by
`/S`): its result never prevents the installation, with or without `/F`.

### /V Flag

Skips the vertical retrace wait in the 4F07h BL=80h and BL=82h handlers. Useful
on systems where the retrace loop causes issues. Can be toggled on an already-installed TSR.

### /M Flag

Overrides the VRAM size reported by the VBIOS (`VbeInfoBlock.TotalMemory`).
Useful when the BIOS reports an incorrect value. Accepts values in KB from
256 to 262144 (256KB–256MB), rounded down to a multiple of 64KB.

---

## Compatibility

### Supported hardware (reports received with NEWAX 0.12 beta and earlier)

| Card | PCI_ID | Rev | SUBSYS_ID | Notes | Submitter |
| ---- | ------ | --- | --------- | ----- | --------- |
| GeForce RTX 4060 Ti | 10DE:2803 | A1 | 10B0:F314 | 4F07h/4F06h broken in VBIOS | ockiller |
| NVIDIA RTX A4000 (Ampere) | 10DE:24B0 | A1 | 103C:14AD | 4F07h/4F06h broken; /M:16384 | LSS10999 |
| GeForce GTX 1050 | 10DE:1C81 | A1 | 1458:3766 | 4F07h broken in VBIOS | Marco Pistella |
| GeForce GT 1030 | 10DE:1D01 | A1 | 1462:8C98 | 4F07h broken in VBIOS | Marco Pistella |
| GeForce GTX 970 | 10DE:13C2 | A1 | 3842:2974 | 4F07h broken in VBIOS | RayeR |
| GeForce GTX 970 | 10DE:13C2 | A1 | 1462:3161 | 4F07h broken in VBIOS | Falcosoft |
| GeForce GTX 650 | 10DE:0FC6 | A1 | 1458:3553 | 4F07h broken in VBIOS | EduBat |
| GeForce GT 740 | 10DE:0FC8 | A1 | 10DE:0FC8 | 4F07h broken; /M:16384 | Marco Pistella |
| GeForce GTX 550 Ti | 10DE:1244 | A1 | 0000:0000 | /M:16384 | Marco Pistella |
| GeForce 210 | 10DE:0A65 | A2 | 1043:8490 | /M:16384 | Marco Pistella |
| GeForce 210 | 10DE:0A65 | A2 | 1043:852D | /M:16384 | Marco Pistella |
| GeForce 8400 GS | 10DE:0422 | A1 | 1ACC:0851 | /M:16384 | Marco Pistella |

### Not supported hardware (Old CRTC mode — pre-G80)

| Card | PCI_ID | Rev | SUBSYS_ID | Notes | Submitter |
| ---- | ------ | --- | --------- | ----- | --------- |
| Quadro FX 540 | 10DE:014E | A2 | 10DE:02D1 | | ockiller |
| GeForce 7025 (IGP) | 10DE:03D6 | A2 | 1043:83A4 | Integrated GPU | Marco Pistella |
| GeForce 6200 | 10DE:0221 | A1 | 10B0:0403 | | EduBat |
| Quadro FX 4500 | 10DE:009D | A1 | 10DE:0322 | | DoZator |
| GeForce4 MX 4000 | 10DE:0185 | C1 | 1043:8193 | | Marco Pistella |
| GeForce4 MX 440 | 10DE:0171 | A3 | 1554:10E2 | | Marco Pistella |
| GeForce2 MX/MX 400 | 10DE:0110 | B2 | 0000:0000 | | Marco Pistella |
| Riva TNT2 Model 64/64 Pro | 10DE:002D | 15 | 0000:0000 | | Marco Pistella |
| Vanta/Vanta LT | 10DE:002C | 15 | 10DE:0072 | | Marco Pistella |

**More testing needed — please report your results in the Vogons thread.**

---

## Building

```
TASM NEWAX.ASM /m /w2
TLINK NEWAX.OBJ /t
```

`BUILD.BAT` runs both commands and removes the intermediate files.
Produces `NEWAX.COM` (4476 bytes). Requires `CONST.INC` and `STRUCT.INC` in the same directory.
Built with Borland TASM 4.1 and TLINK 7.1: no errors and no warnings at `/w2`. The `/m` switch
makes TASM do as many passes as it needs to give every jump its shortest form. The `JUMPS`
directive is only seen by TASM.

---

## Technical Notes

- NEWAX identifies itself via INT 10h AX=4F17h BX='MP' (MPID mechanism). The resident
  copy answers AX=004Fh, ES=its segment and BX=its version signature (0013h in 0.13).
  A copy with a different signature, including every NEWAX up to 0.12, which leaves BX
  unchanged, is reported as "Another version of NEWAX is installed" and is left alone
- All extended CRTC writes use the unlock sequence (CRTC 3Fh ← 57h); the registers are
  left unlocked
- CRTC registers are written with 16-bit OUT instructions (index in AL, data in AH)
- Hardware compatibility verified at install time via 4F06h oracle test
- Scanline length, start address and page count are validated against the actual VRAM
  size, using 32-bit arithmetic to prevent overflow
- TSR resident size: 1472 bytes (92 paragraphs) including the PSP. The 256 bytes of the
  mode information buffer used by 4F02h are not extra memory: they overlap the PSP
  from offset 5Ch (FCB and command tail area) and the first bytes of the program,
  which are only needed during installation. The state of the open mode (bank count,
  display start, bytes per pixel) lives in the first bytes of the reserved area of that
  buffer: a bank count of 0 means that no mode handled by NEWAX is open

---

## Acknowledgements

Special thanks to **Falcosoft** for first documenting the Nvidia VESA VBIOS bug,
for his [original Vogons thread](https://www.vogons.org/viewtopic.php?t=57420),
and for extensive real-hardware testing and technical feedback throughout development.

Thanks to **LSS10999**, **ockiller**, **RayeR**, **EduBat** and **DoZator** for
hardware testing, bug reports and technical contributions.

---

## License

MIT License — © 2026 Marco Pistella
