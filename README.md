# procon2-mac

Native macOS support for the **Nintendo Switch 2 Pro Controller** (and other
Switch 2 controllers) — no Python, no libusb, no kexts. A single Swift binary
that talks to the controller with Apple's `IOUSBHost` and `IOHIDManager`
frameworks.

## Why this exists

macOS (as of 26.x) does not support the Switch 2 Pro Controller: it uses
Bluetooth LE with a custom Nintendo protocol, and over USB-C it stays silent
until it receives a proprietary handshake. This tool sends that handshake so
the controller becomes a normal HID device that Steam and other apps can read.

## Quick start

**Wired play** (no Apple Developer account needed):

```sh
swift build -c release
sudo cp .build/release/procon2 /usr/local/bin/   # or /opt/homebrew/bin
procon2 enable      # with the controller plugged in via USB-C
procon2 monitor     # verify input, then play in Steam/Chrome/emulators
```

**Wireless play** additionally needs the DriverKit virtual gamepad — see
[CONTRIBUTING.md](CONTRIBUTING.md) for build/signing steps (requires a paid
Apple Developer membership). Once the driver is approved:

```sh
procon2 bridge      # controller in pairing mode: hold sync until LEDs sweep
```

## Usage

```sh
procon2 <command>
```

| Command | What it does |
|---|---|
| `procon2 enable` | Send the init handshake to a USB-connected controller (`-v` for protocol replies) |
| `procon2 monitor` | Live decoded view of buttons + sticks (`--raw` for a hex diff view) |
| `procon2 daemon` | Stay running and auto-enable any Switch 2 controller that gets plugged in |
| `procon2 rumble [secs]` | Play an HD-haptic test pattern |
| `procon2 learn` | Interactive wizard that maps the report layout from button presses |
| `procon2 steam` | Launch Steam with an SDL mapping for the controller |
| `procon2 status` | Report USB + HID state |

Typical flow: plug the controller in via USB-C → `procon2 enable` →
`procon2 monitor` to verify → play.

## Controller reference

- [Hardware](docs/controller.md): specifications, USB IDs and interfaces
- [Reports](docs/reports.md): buttons, sticks, motion, battery and rumble data
- [Commands](docs/commands.md): startup sequence, and commands never to send
- [Bluetooth](docs/bluetooth.md): discovery, channels and pairing

## Auto-enable at login

A LaunchAgent (`~/Library/LaunchAgents/com.procon2.daemon.plist`) runs
`procon2 daemon` at login so the controller is enabled the moment it is
plugged in. Logs: `~/Library/Logs/procon2.log`. Disable with
`launchctl bootout gui/$UID/com.procon2.daemon`.

## Wireless (Phases 2+3) — how it works

```
ProCon 2 ──BLE──▶ procon2 bridge ──feature report 0x7F──▶ VirtualPadDriver.dext
(controller)      (user process)                           (virtual "Switch 2 Pro
                       ▲                                    Controller", VID 057E
                       └──rumble via GetReport(0x7F)◀──     PID 2069) ──▶ games
```

- **BLE**: the controller streams input over a custom Nintendo service. See
  [docs/bluetooth.md](docs/bluetooth.md).
- **Virtual gamepad**: a DriverKit extension (`VirtualPad/`) publishes an
  `IOUserHIDDevice` with the real controller's descriptor + one extra vendor
  **feature report `0x7F`** used as control channel. `SetReport(feature 0x7F)`
  wraps an input report to publish; `GetReport(feature 0x7F)` drains rumble
  output from games. This avoids DriverKit user clients entirely — both
  user-client entitlements (`allow-any-userclient-access`,
  `userclient-access`) require Apple approval, but plain HID report I/O
  needs none.
- Setup: build `VirtualPad/VirtualPad.xcodeproj` (paid Apple Developer team
  needed for DriverKit signing; the HID family capabilities auto-provision),
  copy `ProCon2VirtualPad.app` to `/Applications`, run once, approve in
  System Settings. Then `procon2 bridge` — no sudo.
- Gotchas discovered: the embedded dext's folder name must equal its bundle
  identifier; sysextd's upgrade-replace flow can wedge (fresh bundle ID
  sidesteps it); dexts log invisibly to `log show` — debug via `ioreg`.

## Roadmap

- [x] **Phase 1 — USB**: enable handshake, input decoding, Steam (wired)
- [x] **Rumble over USB**: HD-haptic streaming via output report 0x02
- [x] **Phase 2 — Bluetooth LE**: CoreBluetooth client, wireless input
- [x] **Phase 3 — Virtual gamepad**: DriverKit device; wireless play in
  Steam, browsers (cloud streaming), emulators via `procon2 bridge`
- [x] Wireless HD rumble: games' 5-byte LRA haptic frames pass through the
  virtual pad to the BLE rumble characteristic verbatim (8ms poll cadence,
  idle-frame safety stop). Feels identical to wired.
- [x] Player LED over BLE
- [ ] Gyro/IMU forwarding over the bridge
- [ ] Battery level reporting

## Credits & disclaimer

Protocol knowledge builds on
[ikz87/NSW2-controller-enabler](https://github.com/ikz87/NSW2-controller-enabler),
[Nohzockt/Switch2-Controllers](https://github.com/Nohzockt/Switch2-Controllers),
[HandheldLegend/procon2tool](https://handheldlegend.github.io/procon2tool/),
[ndeadly/switch2_controller_research](https://github.com/ndeadly/switch2_controller_research),
[dannydarvish/Switch2ProMac](https://github.com/dannydarvish/Switch2ProMac) and
especially [darthcloud/BlueRetro](https://github.com/darthcloud/BlueRetro), plus
measurements from real hardware documented in [docs](docs/controller.md) and
`procon2-mapping.json`.

This project is not affiliated with or endorsed by Nintendo. "Nintendo
Switch" is a trademark of Nintendo. Use at your own risk; poking undocumented
firmware commands can change controller state (see CONTRIBUTING.md).

Licensed under the [MIT License](LICENSE).
