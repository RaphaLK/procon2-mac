# Bluetooth

The controller uses Bluetooth LE with a custom Nintendo protocol, so standard HID
drivers don't work with it. Details are from the community
[bluetooth_interface.md](https://github.com/ndeadly/switch2_controller_research/blob/a3306b473acff0d6844fb1e288883a3940df0baf/bluetooth_interface.md) and
[BlueRetro](https://github.com/darthcloud/BlueRetro); this project uses the
channels marked below. Source labels are explained in
[controller.md](controller.md).

## Finding the controller

Hold Sync until the LEDs sweep. The controller then advertises manufacturer data:

| Offset | Size | Value |
|---|---|---|
| 0 | 2 | `0x0553` (Nintendo) |
| 5 | 2 | Vendor ID `0x057E` |
| 7 | 2 | Product ID `0x2069` |
| 11 | 1 | `0x81` when waking the console, otherwise 0 |
| 12 | 6 | Paired host address, or zeros |

Multi-byte values are little-endian.

## Channels

All are in service `AB7DE9BE-89FE-49AD-828F-118F09DF7FD0`.

| Characteristic | Purpose | Used here |
|---|---|---|
| `AB7DE9BE-89FE-49AD-828F-118F09DF7FD2` | Input [report `0x05`](reports.md#input-report-0x05-bluetooth) | Yes |
| `7492866C-EC3E-4619-8258-32755FFCC0F8` | Input [report `0x09`](reports.md#input-report-0x09-usb), same layout as USB | No |
| `CC483F51-9258-427D-A939-630C31F72B05` | Rumble | Yes |
| `649D4AC9-8EB7-4E6C-AF44-1EA54FE5F005` | Commands | Yes |
| `C765A961-D9D8-4D36-A20A-5315B111836A` | Command responses | `ledtest` only |
| `3DACBC7E-6955-40B5-8EAF-6F9809E8B379` | Rumble and command combined | No |
| `4147423D-FDAE-4DF7-A4F7-D23E5DF59F8D` | Firmware update. **Never write to this.** | No |

Input starts as soon as you subscribe to an input characteristic.

## Pairing

- Pairing isn't needed to read input.
- The controller has its own pairing method and disconnects if the host tries
  standard Bluetooth pairing.
- The console needs a saved pairing for reconnecting and wake-up. Don't send
  [pairing commands](commands.md#never-send).

## Timing

The console uses a 5 ms connection interval, below the 7.5 ms minimum in the
Bluetooth specification. The controller doesn't ask for a faster interval itself,
so the host's default limits the input rate. The rate on macOS hasn't been
measured.
