# ENDORFY Thock V2 — configuration protocol

Reverse-engineered from the official web configurator (https://software.endorfy.com/thock-v2/,
app version V0.1.1.1) and verified read-only against a
Thock V2 75% Wireless (K90) on macOS. The firmware update (report 5) is described at the end; the port
implements it byte-for-byte, but it has only been dry-run, never sent to a keyboard.

## Devices

| Model (layout chunk) | Name | VID | Wired PID | 2.4 GHz PID |
|---|---|---|---|---|
| K90-US | Thock V2 75% Wireless | 0x3738 | 0xC4 (196) | 0xC5 (197) |
| K90 CZ (uses K90 layout) | Thock V2 75% Wireless | 0x3738 | 0xD4 (212) | 0xD5 (213) |
| K90-DE | Thock V2 75% Wireless | 0x3738 | 0xCC (204) | 0xCD (205) |
| K82-US | Thock V2 TKL Wireless | 0x3738 | 0xC0 (192) | 0xC1 (193) |
| K82-w-US | Thock V2 TKL Wireless | 0x3738 | 0xF4 (244) | 0xF5 (245) |
| K87-US | Thock V2 Wireless | 0x3738 | 0xC6 (198) | 0xC7 (199) |
| K89-US | Thock V2 Compact Wireless | 0x3738 | 0xC2 (194) | 0xC3 (195) |
| K89-w-US | Thock V2 Compact Wireless | 0x3738 | 0xF6 (246) | 0xF7 (247) |
| K89-ws-US | Thock V2 Compact | 0x3738 | 0xF8 (248) | — |
| K100-US | k100-US | 0x3738 | 0xBC (188) | 0xBD (189) |

Config interface: usage page **0xFF1C**, usage **0x92**, report ID **4**. It shares an IOHIDDevice with
the keyboard collection, so macOS requires Input Monitoring permission to open it.
Firmware updates use report ID **5** on the same interface: usage page 0x0001 usage 0 with 32-byte
reports on the wired keyboard, usage page 0xFFEF usage 0 with 63-byte reports on the receiver.

The config "device id" used for stored profiles and exported files is the VID and both PIDs as
decimal strings joined: K90 → `"14136196197"`.

## Framing

Output report 4, 63 data bytes (64 on the wire with the report ID):

```
[0]=0x00 [1]=0x00 [2]=cmd [3]=len [4]=offLo [5]=offHi [6]=0x00 [7..]=payload, zero padded
```

The reply is input report 4 in the same layout. It is accepted when it has at least 7 bytes and
data[2]==cmd (validator `Te`; the byte0/byte1/byte6 options its callers pass are never read, and the
K90 sets data[6]=0xFF in its 0x26 and 0xB3 replies). Payload is data[7 ..< 7+data[3]].

Chunk size: 56 bytes wired, 24 bytes through the 2.4 GHz receiver. The configurator builds 31-byte
packets for the receiver, but the receiver's report descriptor declares 63 bytes. macOS passes a short
report through unchanged, and the receiver ignores it: no reply ever comes. The port therefore pads every
packet with zeros to the declared length (verified on the K90 receiver, 2026-12-26).
For a table of `total` bytes on page `p`, chunk `i` has `off = i*chunk + p*total` and
`len = min(chunk, total - i*chunk)`. 4 s timeout per chunk, about 2 ms between chunks.

Every table transaction is wrapped: begin `01 18 00 00 00`, then the chunks, then end
`02 18 00 00 00`. A single lock queue serialises all transactions.

## Fixed commands (no begin/end; 2 s timeout, 3 tries)

| cmd | bytes after 00 00 | meaning | reply |
|---|---|---|---|
| 0x01 | 01 18 00 00 00 | begin | echo |
| 0x02 | 02 18 00 00 00 | end | echo |
| 0x0D | 0D 18 00 00 00 | factory reset | echo |
| 0xAA | AA 00 00 00 00 | keyboard online (2.4 GHz) | data[7]==FF or data[8]==FF → online |
| 0x1A | 1A 06 00 00 00 | battery | data[7] = percent (decimal) |
| 0xB3 | B3 00 00 00 00 | keyboard firmware | "V" + hex(data[8],2)+hex(data[7],2) digits joined by "." |
| 0x29 | 29 00 00 00 00 | receiver firmware | same format as B3 |
| 0x30 | 30 00 00 00 00 | unknown flag | data[7]==0 ? 0 : 1 |
| 0x1C | 1C 18 00 00 00 | unknown | — |

Observed on the K90 over cable: 0x1A answers `… 1A 06 00 00 00 5B 01` (91 %). 0xB3 answers
`00 00 B3 00 00 00 FF 00 00`, which `Te` accepts, so the official app shows "V0.0.0.0" over cable. Through the receiver with the keyboard asleep, 0xAA answers 0 (offline) and the
others time out.

## Tables

| read | write | size | page | contents |
|---|---|---|---|---|
| 03 | — | 34 | 0 | basic info (`AA 55 …`) |
| 05 | 06 | 1 / 64 | 0 / profile | current profile / functional area |
| 07 | — | 384 | 0 | factory key matrix (used to map layout keys to matrix indices) |
| 08 | 09 | 384 | 0 Win, 1 Mac | base layers |
| 26 | 27 | 384 | 0 Fn1, 1 Fn2 | Fn layers |
| 0A | 0B | 384 | 0 | per-key RGB for the Custom light mode, `R G B` per matrix index |
| 1B | — | 384 | 0 | default per-key light |
| — | 15 | n | 0 | macro blob |

### Functional area (64 bytes, profile 0)

| offset | meaning |
|---|---|
| 0 | profile |
| 1 | main light mode command (01–14, see layout `mainBackLight`) |
| 2 | brightness 0–4 |
| 3 | speed, stored inverted: 4 − level |
| 4 | direction: 00 = Direction 1, FF = Direction 2 |
| 5 | multicolour switch: FF = multicolour (colour picker disabled), 00 = single colour from bytes 6–8 |
| 6, 7, 8 | R, G, B |
| 18 | colour preset 00–03 |
| 19 | swap WASD/arrows (1/0) |
| 20 | 6-key rollover: 00 = on, FF = off (NKRO) |
| 21 | Windows key lock: FF on, 00 off |
| 22 | polling rate index 0–3 = 125/250/500/1000 Hz |
| 27 | MAC mode (1/0) |
| 28, 29, 30 | number row↔F row, R-Alt area↔arrows, Y/U/I↔navigation (not enabled on K90) |

Changing a field rewrites the whole 64-byte area with command 06.

### Key codes (3 bytes per matrix index, 128 indices)

- `20 00 uu` — keyboard usage `uu`; `20 mm uu` — with modifier mask `mm`
- `20 08 0C` and similar — system shortcuts
- `30 lo hi` — consumer usage (e.g. `30 E9 00` volume up)
- `10 bb 00` — mouse button
- `70 ii mm` — macro `ii` (0-based) played in mode `mm` (3 = loop while held, 2 = loop until another key is pressed, 0 = play once)
- `A0 01 00` — Fn (not remappable; Fn keys cannot be bound on layers 2/3)

### Macro blob (command 15)

```
AA 55 | lo hi (count*26) | lo hi (count) | 10 × 00
offset table: count × (lo hi), the first is 16 + count*2, each next += 4 + len(previous macro data)
each macro: lo hi (events) 00 00 | events…
event: delayLo delayHi flags code
  flags = (press ? 0x80 : 0) | type ; type 9 modifier, 10 keyboard, 1 mouse
```

Limits on K90: 16 macros, 40 events per macro, 900 bytes in total, macroSize 1024.
The keyboard cannot return macros, so the configurator keeps them on the computer per profile
and rewrites the whole blob on every change.

## Local data

- Profiles (IndexedDB `Dx` store, keyed by device id): `{fileID, name, createConfigFile,
  funcInformationInfo, keyColorInformation, basicDeviceInfo, macMatrixInformation,
  fn1MatrixInformation, fn2MatrixInformation, macroInfo}`. fileID 0 is "Onboard Config 1".
  At most 10 custom configurations.
- Applying a profile writes func (06), matrices 09 p0/p1, 27 p0/p1, colours (0B), then macros (15).
- Export: `.ENDORFY` file holding CryptoJS `AES.encrypt(JSON, "ENDORFYWebHub")` (OpenSSL "Salted__"
  format, EVP_BytesToKey-MD5, AES-256-CBC) as base64 text. JSON is
  `{id, deviceType, funcInformationInfo, keyColorInformation, basicDeviceInfo, macMatrixInformation,
  fn1MatrixInformation, fn2MatrixInformation, macroInfo}` with byte arrays as hex strings. Import is
  refused unless `id` and `deviceType` match the connected keyboard.

## Firmware update (report 5)

Source: `FirmwareUpgradeDialog` in DriveGather-dMTBMG75.js. Implemented in
`EndorfyCore/Firmware.swift` and checked against the original functions run in Node (tests in
`FirmwareTests.swift`).

**Files.** `https://software.endorfy.com/thock-v2/firmware/<folder>/keyboard_encrypt.bin` or
`dongle_encrypt.bin`. Folders by PID: 212/213 `KA90-CZ`, 192/193 `K82-US`, 196/197 `K90-US`,
198/199 `K87-US`, 194/195 `K89-US`, 244/245 `K82-W-US`, 248 `K90-WS-US`. A file is the 8 bytes
`Eevision` followed by the image XORed with a 64-byte key (`ox[0]`). The decoded image is a Telink
binary: `KNLT` at offset 8, the image size at 0x18, and at the end a CRC-32 of everything before it
(reflected, initial 0xFFFFFFFF, no final inversion). The original checks none of this; the port checks
all of it. K90-US as of 2026-12-11: keyboard image 124,996 bytes (7,813 lines), receiver 23,236 bytes.

**Packets.** Each packet is built as a JavaScript array starting with the report ID, then `V3` drops
that first element and copies the rest into a zeroed 63-byte buffer. `V3` then waits, with no timeout,
for the next input report. A block record is `[n & 0xFF, n >> 8, 16 image bytes (last block padded
with FF), CRC-16 LE]`, where n is the 16-byte line number and the CRC is `Y`, CRC-16/MODBUS over the
first 18 bytes.

| Step | Keyboard (wired, `wx` / `Bx` / `lx`) | Receiver (`ux` / `Rx` / `Ix`) |
|---|---|---|
| start | `0B 01 09 05 04 52 28 00 01` + FF to 32 bytes | `02 02 00 01` + FF to 63 bytes |
| data | `1D 01 1B 17 04 52 28 00` + one record + `00 00 00 00` | `02 <used> 00` + up to 3 records, FF to 60 |
| end | `0F 01 0D 09 04 52 28 00 02 FF a b c d FF` + FF to 28 | `02 06 00 02 FF a b c d` + FF to 63 |

`a b` and `c d` are meant to be (lines − 1) and (65537 − lines) as little-endian words, but `K0` runs
JavaScript `Number()` on their uppercase hex text. That reads the text as a decimal number: "1234"
becomes 1234, "1E84" becomes 1×10⁸⁴, and any other letter gives NaN, which comes out as 00. For the
K90 files every one of these bytes is 00. The port sends exactly what the original sends.

Progress is ⌊sent / lines × 100⌋ for the keyboard and ⌊sent / (lines / 3) × 100⌋ for the receiver.
After the last data packet the dialog shows success and sends the end command without waiting, and
the device restarts.

**Port differences.** The bytes sent are identical. The differences are in how the port handles
errors and safety:
- Packets are sent at the declared report length, 32 bytes on the wired keyboard. The port refuses to
  drop any byte that isn't zero padding.
- Only replies on report 4 or 5 count as acknowledgements. The original takes any non-keyboard input
  report, so a consumer-key press could count.
- There are timeouts: 30 s for the start command and 10 s per data packet. The original has none and
  can hang forever.
- If the download or decoding fails, nothing is sent. The original goes on to show success and sends
  an end command with lines = 0.
- A disconnect before the last data packet is written is a failure. A disconnect after it, while
  waiting for the last reply, counts as success: the device has restarted.
- While flashing, the app keeps the system awake, disables the window's close button and refuses to
  quit.
- PID 248 (Thock V2 Compact, "28A") uses a different boot-loader protocol (`dn`: report 4
  `EE EE 00`, then feature reports on boot device 0C45:7687) and is not ported.

