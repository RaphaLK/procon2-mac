# Input and rumble reports

Offsets are in bytes and **exclude the report ID**. Source labels are explained in
[controller.md](controller.md). Community details come from
[hid_reports.md](https://github.com/ndeadly/switch2_controller_research/blob/a3306b473acff0d6844fb1e288883a3940df0baf/hid_reports.md).

| Report | Direction | Used by this project for |
|---|---|---|
| `0x09` | Input | USB input, and what the virtual gamepad sends to games |
| `0x05` | Input | Bluetooth input |
| `0x02` | Output | Rumble |

## Sticks

Each stick is two 12-bit values in three bytes, centred near 2048. Up is the
larger value (community). Values are raw: no factory calibration is applied.

```
x = b0 | (b1 & 0x0F) << 8
y = b1 >> 4 | b2 << 4
```

## Input report `0x09` (USB)

About 60 reports per second (measured).

| Offset | Size | Field | Source |
|---|---|---|---|
| 0 | 1 | Counter | Measured |
| 1 | 1 | Power: bit 0 external power, bit 1 charging, bits 2-5 battery level 0-9 | Community |
| 2 | 3 | Buttons | Measured |
| 5 | 3 | Left stick | Measured |
| 8 | 3 | Right stick | Measured |
| 11 | 1 | Unknown | |
| 12 | 1 | NFC state | Community |
| 13 | 1 | Headset state | Community |
| 14 | 1 | Motion data length: 0, 30 or 40 | Community |
| 15 | 40 | Motion data, packed in an unknown format | Community |
| 55 | 8 | Reserved | Community |

**Sources disagree:** this project's earlier notes placed a timer at 16-17 and
motion data from 22. Check on hardware before relying on either.

| Byte | bit 0 | bit 1 | bit 2 | bit 3 | bit 4 | bit 5 | bit 6 | bit 7 |
|---|---|---|---|---|---|---|---|---|
| 2 | B | A | Y | X | R | ZR | + | RStick |
| 3 | Down | Right | Left | Up | L | ZL | − | LStick |
| 4 | Home | Capture | GR | GL | C | | | |

The HID descriptor declares 21 buttons in this order plus X/Y/Rx/Rz axes. The
D-pad is **buttons, not a hat switch** (measured).

## Input report `0x05` (Bluetooth)

The button order differs from USB. Buttons and sticks match our parser; the rest
is from the community notes.

| Offset | Size | Field |
|---|---|---|
| 0 | 4 | Counter |
| 4 | 4 | Buttons |
| 10 | 3 | Left stick |
| 13 | 3 | Right stick |
| 25 | 6 | Magnetometer X/Y/Z |
| 31 | 2 | Battery voltage in mV |
| 33 | 1 | Charging state |
| 42 | 18 | Motion data, below |

| Byte | bit 0 | bit 1 | bit 2 | bit 3 | bit 4 | bit 5 | bit 6 | bit 7 |
|---|---|---|---|---|---|---|---|---|
| 4 | Y | X | B | A | | | R | ZR |
| 5 | − | + | RStick | LStick | Home | Capture | C | |
| 6 | Down | Up | Right | Left | | | L | ZL |
| 7 | GR | GL | | | Headset | | | |

Motion data is little-endian, and only present once the motion feature is
[enabled](commands.md#features):

| Offset | Size | Field | Scale |
|---|---|---|---|
| 42 | 4 | Timestamp | microseconds |
| 46 | 2 | Temperature | offset from 25 °C, 1/126.9 °C per unit |
| 48 | 6 | Accelerometer X/Y/Z, signed | ±8 g over the 16-bit range |
| 54 | 6 | Gyroscope X/Y/Z, signed | ±2000 °/s over the 16-bit range |

## Rumble report `0x02`

Over USB the report is 63 bytes, sent about every 4 ms. The frame format comes
from HandHeldLegend's procon2tool, and works on hardware.

| Offset | Size | Field |
|---|---|---|
| 0 | 1 | `0x50` plus a 4-bit rolling counter |
| 1 | 5 | Left haptic frame |
| 16 | 1 | Same as offset 0 |
| 17 | 5 | Right haptic frame |

An all-zero frame stops the motors. Over Bluetooth the same layout follows a
leading zero byte, in a 42-byte write. BlueRetro's `sw2.h` documents how each
frame packs frequency and amplitude.

**macOS:** the buffer passed to `IOHIDDeviceSetReport` must include the report
ID. Without it the call succeeds but the controller ignores the report.

## Known gap in this project

The wireless bridge always sends `0x1F` in the power byte, so games see a
charging battery at level 7 of 9.
