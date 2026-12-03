# procon2-mac

Switch 2 Pro Controller support for macOS: a Swift CLI (`Sources/procon2`) and
a DriverKit virtual gamepad for wireless play (`VirtualPad`).

## Workflow: trunk-based development

- Work directly on `master` in small, self-contained commits. Use a
  short-lived branch only for risky work, and merge it back quickly.
- Run `swift build` and `swift test` before each commit.

## Remotes

- `origin` (`RaphaLK/procon2-mac`) is our fork. Push only here.
- `upstream` (`caqlayan/procon2-mac`) is the original owner's repository.
  Fetch only: never push to it or re-enable its push URL.
- Pull requests from a fork target the original by default. Open one against
  `upstream` only when explicitly asked.

## Controller reference

Read the relevant page before changing protocol code, and update it when you
learn something new.

- `docs/controller.md`: hardware specs, USB IDs and interfaces
- `docs/reports.md`: input and rumble report layouts, button bits
- `docs/commands.md`: command format, startup sequence, commands never to send
- `docs/bluetooth.md`: discovery, channels, pairing, timing

## Testing

- Tests live in `Tests/procon2Tests/`. Cover logic that doesn't need hardware.
- Changes to bytes sent to the controller also need a check on real hardware.
  Read the protocol ground rules in `CONTRIBUTING.md` first.
