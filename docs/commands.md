# Controller commands

Commands configure the controller. Over USB they go to the bulk endpoint on
interface 1; over Bluetooth, to the [command channel](bluetooth.md#channels).
Except where noted, meanings are from the community
[commands.md](https://github.com/ndeadly/switch2_controller_research/blob/a3306b473acff0d6844fb1e288883a3940df0baf/commands.md). Source labels are explained in
[controller.md](controller.md).

**Never send bytes whose meaning you don't know.** See the ground rules in
[CONTRIBUTING.md](../CONTRIBUTING.md).

## Format

| Byte | Field |
|---|---|
| 0 | Command |
| 1 | `0x91` request, `0x01` response |
| 2 | `0x00` USB, `0x01` Bluetooth |
| 3 | Subcommand |
| 4 | Unknown |
| 5 | Payload length (in requests) |
| 6-7 | Zero |
| 8+ | Payload |

Commands are written below as `command/subcommand`.

## Never send

| Command | Why |
|---|---|
| `0D/*` | Firmware update. A bad address can brick the controller. |
| `02/02`, `02/03`, `02/05` | Write or erase flash memory |
| `15/*` | Bluetooth pairing. `15/03` saves the pairing to the controller. |
| `03/07`, `03/08`, `03/09` | Send, clear or store pairing data |

`03/01` makes the controller try to wake the console.

## Startup sequence

What `procon2 enable` sends, in order (`ProCon2.initCommands`). Other projects
also send `15/*` and `03/01`; we leave them out for the reasons above.
**This shorter sequence has not been tested on hardware yet.**

| # | Command | Purpose |
|---|---|---|
| 1 | `03/0D` | Initialise USB |
| 2 | `07/01` | Unknown |
| 3 | `16/01` | Unknown |
| 4 | `09/07` | Player LEDs off |
| 5 | `0C/02` | Set which features may be enabled |
| 6 | `11/03` | Unknown |
| 7 | `0A/08` | Send vibration data |
| 8 | `0C/04` | Enable features |
| 9 | `03/0A` | Select input report `0x09` |
| 10 | `10/01` | Read firmware version |
| 11 | `01/0C` | Unknown (NFC group) |
| 12 | `0A/02` | Play a vibration sample |
| 13 | `09/07` | Player 1 LED on |

The code calls `03/0A` "enable haptics". According to the community notes it
selects the input report instead.

## Features

`0C/02` sets the allowed features and `0C/04` turns them on. The first payload
byte is a bitmask:

| Mask | Feature |
|---|---|
| `0x01` | Buttons |
| `0x02` | Sticks |
| `0x04` | Motion sensors |
| `0x20` | Rumble |
| `0x80` | Magnetometer |

We send `0x27` over USB: buttons, sticks, motion and rumble. The wireless bridge
doesn't send these commands yet.

## Other useful commands

| Command | Purpose |
|---|---|
| `09/07` | Set player LEDs from a bitmask. Bluetooth frame: `09 91 01 07 00 08 00 00`, the bitmask, then seven zeros. |
| `0B/03` | Read battery voltage |
| `0B/04` | Read charge status |

Some community scripts send `30 01 00 30 …` as a Bluetooth LED command. That
misreads the protocol, since `0x01` marks a response, and has undefined effects.
