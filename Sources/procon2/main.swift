import Foundation

// Line-buffer stdout even when redirected to a file (launchd log).
setvbuf(stdout, nil, _IOLBF, 0)

func log(_ message: String) {
    print(message)
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("error: " + message + "\n").utf8))
    exit(1)
}

/// The HID device is present even before the handshake, so check for actual input.
func enableIfSilent() {
    guard !HIDMonitor.receivesReports(timeout: 1.5) else { return }
    log("No input from the controller yet — running `enable` first...")
    do { _ = try USBEnabler().enable() } catch { fail("\(error)") }
    Thread.sleep(forTimeInterval: 1.0)
}

let usage = """
procon2 — Nintendo Switch 2 Pro Controller support for macOS

USAGE: procon2 <command> [options]

COMMANDS:
  enable            Send the init handshake to a USB-connected controller
                    so it starts reporting input (visible to Steam etc.)
  monitor           Live decoded view of controller input
                    --raw   hex view highlighting changed bytes
  learn             Interactive wizard: press each button once to record
                    the true USB report layout (writes procon2-mapping.json)
  daemon            Keep running; auto-enable whenever a controller is
                    plugged in over USB
  rumble [secs]     Play a haptic test pattern on the controller
  ble               Connect wirelessly (Bluetooth LE) and show live input
                    --raw   hex view of BLE notifications
  bridge            Wireless play: BLE controller → virtual gamepad (needs
                    the VirtualProCon2 driver extension activated)
  steam             Launch Steam with the ProCon 2 button mapping
  status            Show whether a controller is connected / enabled
  help              Show this help

TYPICAL FLOW:
  1. Plug the controller in via USB-C
  2. procon2 enable
  3. procon2 monitor        (verify input works)
  4. procon2 steam          (play)
"""

let arguments = Array(CommandLine.arguments.dropFirst())
let command = arguments.first ?? "help"

switch command {
case "enable":
    let verbose = arguments.contains("--verbose") || arguments.contains("-v")
    do {
        let pid = try USBEnabler().enable(verbose: verbose)
        log("Verifying that input reports are flowing...")
        if HIDMonitor.receivesReports(timeout: 3.0) {
            log("✓ \(pid.name) is enabled and reporting input.")
            log("  Run `procon2 monitor` to see live input, or `procon2 steam` to play.")
        } else {
            log("Init sequence sent, but no input reports arrived within 3s.")
            log("Try unplugging/replugging the controller, then run `procon2 enable` again.")
            exit(2)
        }
    } catch {
        fail("\(error)")
    }

case "monitor":
    let raw = arguments.contains("--raw")
    enableIfSilent()
    HIDMonitor(rawMode: raw).run()

case "bridge":
    var ledBits: UInt8 = 0x01 // player 1
    if let flagIndex = arguments.firstIndex(of: "--led"), flagIndex + 1 < arguments.count,
       let value = UInt8(arguments[flagIndex + 1], radix: 16) {
        ledBits = value
    }
    Bridge.run(ledBits: ledBits)

case "ble":
    let rawMode = arguments.contains("--raw")
    let ble = BLEController()
    let liveView = LiveInputView()
    var lastRaw: [UInt8] = []
    ble.start { data in
        if rawMode {
            if data != lastRaw {
                let shown = data.prefix(20).map { String(format: "%02X", $0) }.joined(separator: " ")
                print("[\(data.count)B] \(shown)")
                lastRaw = data
            }
            return
        }
        if let report = InputReport.parse(bleData: data) { liveView.show(report) }
    }
    CFRunLoopRun()

case "ledtest":
    // Cycle the player LEDs over the BLE command channel while logging every
    // other notify characteristic.
    let candidates: [(String, [UInt8])] = [
        ("SET_LED value 0x01 — expect leftmost only", BLEController.setLEDCommand(0x01)),
        ("SET_LED value 0x02 — expect 2nd only", BLEController.setLEDCommand(0x02)),
        ("SET_LED value 0x04 — expect 3rd only", BLEController.setLEDCommand(0x04)),
        ("SET_LED value 0x08 — expect 4th only", BLEController.setLEDCommand(0x08)),
        ("SET_LED value 0x0F — expect ALL FOUR", BLEController.setLEDCommand(0x0F)),
        ("SET_LED value 0x01 — back to leftmost", BLEController.setLEDCommand(0x01)),
    ]
    let ble = BLEController()
    var reportCount = 0
    ble.onCommandResponse = { channel, data in
        let hex = data.prefix(16).map { String(format: "%02X", $0) }.joined(separator: " ")
        log("  ↩ [\(channel)] \(hex)")
    }
    ble.start(onReady: {
        log("Starting LED cycle — values loop every 2s until stopped.")
        var index = 0
        let timer = Timer(timeInterval: 2.0, repeats: true) { _ in
            let candidate = candidates[index % candidates.count]
            log("→ \(candidate.0)  (inputs so far: \(reportCount))")
            ble.send(candidate.1)
            index += 1
        }
        RunLoop.current.add(timer, forMode: .default)
    }, onReport: { _ in reportCount += 1 })
    CFRunLoopRun()

case "learn":
    enableIfSilent()
    LearnWizard(wide: arguments.contains("--wide")).run()

case "daemon":
    DeviceWatcher().run()

case "rumble":
    let seconds = arguments.compactMap { Double($0) }.first ?? 1.5
    Rumble.test(seconds: seconds)

case "steam":
    SteamLauncher.launch()

case "status":
    if let found = USBEnabler().findDevice() {
        log("USB: \(found.productID.name) connected (vendor interface visible).")
    } else {
        log("USB: no Switch 2 controller found.")
    }
    if !HIDMonitor.devicePresent() {
        log("HID: no controller HID device present.")
    } else if HIDMonitor.receivesReports(timeout: 1.5) {
        log("HID: controller is enabled and streaming input ✓")
    } else {
        log("HID: device present but silent — run `procon2 enable`.")
    }

case "help", "--help", "-h":
    print(usage)

default:
    print(usage)
    fail("unknown command: \(command)")
}
