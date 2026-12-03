import Foundation

/// Diagnostic commands that talk to the controller over Bluetooth LE without
/// needing the virtual gamepad driver.
enum BLECommands {
    /// `procon2 ble`: live input, or a hex view of the notifications.
    static func monitor(rawMode: Bool) {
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
        withExtendedLifetime(ble) { CFRunLoopRun() }
    }

    /// `procon2 ledtest`
    static func ledTest() {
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
        withExtendedLifetime(ble) { CFRunLoopRun() }
    }
}
