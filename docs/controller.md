# Controller hardware

Switch 2 Pro Controller only. See also [reports](reports.md),
[commands](commands.md) and [Bluetooth](bluetooth.md).

How to read the sources in these pages:

- **Measured**: observed on real hardware by this project.
- **Nintendo**: published by Nintendo.
- **Community**: reverse engineered by others, mainly
  [ndeadly/switch2_controller_research](https://github.com/ndeadly/switch2_controller_research/blob/a3306b473acff0d6844fb1e288883a3940df0baf/README.md). Not confirmed here
  unless it says so.

## Specifications

Source: [Nintendo](https://www.nintendo.com/ph/hardware/switch2/accessories/controller.html), read December 2026.

| | |
|---|---|
| Size | about 105 × 148 × 60.2 mm |
| Weight | about 235 g |
| Battery | 1070 mAh lithium-ion, not removable |
| Battery life | about 40 hours |
| Charging time | about 3.5 hours |
| Wireless | Bluetooth, NFC |
| Sensors | Accelerometer, gyroscope |
| Vibration | HD Rumble 2 |
| Audio | 3.5 mm 4-pole jack (CTIA) |
| USB | USB-C |

Buttons: A, B, X, Y, L, R, ZL, ZR, +, −, Home, Capture, C, GL and GR (back),
D-pad, two clickable sticks, and Sync (pairing).

## USB

Source: community [descriptors](https://github.com/ndeadly/switch2_controller_research/blob/a3306b473acff0d6844fb1e288883a3940df0baf/descriptors.md). The interface and bulk
endpoint layout is also measured.

| | |
|---|---|
| Vendor ID | `0x057E` |
| Product ID | `0x2069` |
| Max power | 500 mA |

Other Switch 2 controllers: `0x2066` / `0x2067` (Joy-Con 2) and `0x2073`
(NSO GameCube). The CLI recognises them but they are untested.

| Interface | Purpose | Endpoints |
|---|---|---|
| 0 | HID, silent until enabled | `0x81` in, `0x01` out (interrupt) |
| 1 | Vendor commands | `0x82` in, `0x02` out (bulk) |
| 2-4 | USB audio for the headphone jack | |

**Device version varies.** The community descriptor reports `0x0200`, and other
sources use `0x0101` and `0x0201`. SDL includes this number in its controller
ID, so a mapping has to list each version it should match.
