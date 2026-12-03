@testable import procon2

/// A stand-in for a USB-connected Pro Controller 2, modelled on docs/commands.md.
/// It can't show how real firmware reacts, only that we send what we intend to.
final class SimulatedController: CommandPipe {
    enum Failure: Error {
        case unplugged
        case malformed([UInt8])
        case notAllowed([UInt8])
    }

    /// Every command we may send, as command << 8 | subcommand. Anything else is
    /// rejected, so check "Never send" in docs/commands.md before adding to it.
    static let allowedCommands: Set<Int> = [
        0x010C, 0x030A, 0x030D, 0x0701, 0x0907, 0x0A02, 0x0A08,
        0x0C02, 0x0C04, 0x1001, 0x1103, 0x1601,
    ]

    var unplugAfter = Int.max
    private(set) var received: [[UInt8]] = []
    private(set) var playerLEDs: UInt8 = 0
    private var usbInitialised = false
    private var allowedFeatures: UInt8 = 0
    private var enabledFeatures: UInt8 = 0
    private var selectedReport: UInt8 = 0
    private var pendingReply: [UInt8]?

    func send(_ command: [UInt8]) throws -> Int {
        guard received.count < unplugAfter else { throw Failure.unplugged }
        guard command.count >= 8, command[1] == 0x91, command[2] == 0x00,
              command.count == 8 + Int(command[5]) else { throw Failure.malformed(command) }
        let id = Int(command[0]) << 8 | Int(command[3])
        guard Self.allowedCommands.contains(id) else { throw Failure.notAllowed(command) }

        received.append(command)
        let value = command.count > 8 ? command[8] : 0
        switch id {
        case 0x030D: usbInitialised = true
        case 0x030A: selectedReport = value
        case 0x0907: playerLEDs = value
        case 0x0C02: allowedFeatures = value
        case 0x0C04: enabledFeatures = value & allowedFeatures
        default: break
        }
        pendingReply = [command[0], 0x01, 0x00, command[3], 0, 0, 0, 0]
        return command.count
    }

    func readReply() -> [UInt8]? {
        defer { pendingReply = nil }
        return pendingReply
    }

    /// The input payload for these buttons, or nil while the controller is silent.
    func inputPayload(pressing buttons: SW2Buttons) -> [UInt8]? {
        let buttonsAndSticks: UInt8 = 0x03
        guard usbInitialised, selectedReport == 0x09,
              enabledFeatures & buttonsAndSticks == buttonsAndSticks else { return nil }
        let bits = buttons.rawValue
        return [0x00, 0x00, UInt8(bits & 0xFF), UInt8(bits >> 8 & 0xFF), UInt8(bits >> 16 & 0xFF),
                0x00, 0x08, 0x80, 0x00, 0x08, 0x80] // both sticks centred
            + [UInt8](repeating: 0, count: 52)
    }
}
