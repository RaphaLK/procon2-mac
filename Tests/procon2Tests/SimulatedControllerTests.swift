import XCTest
@testable import procon2

final class SimulatedControllerTests: XCTestCase {
    func testInitSequenceStartsInput() throws {
        let controller = SimulatedController()
        XCTAssertNil(controller.inputPayload(pressing: .a))

        try USBEnabler.sendInitSequence(over: controller, delay: 0)

        XCTAssertEqual(controller.received, ProCon2.initCommands)
        XCTAssertEqual(controller.playerLEDs, 0x01)
        let payload = try XCTUnwrap(controller.inputPayload(pressing: [.a, .gl]))
        let report = try XCTUnwrap(InputReport.parse(payload: payload))
        XCTAssertEqual(report.buttons, [.a, .gl])
        XCTAssertTrue(report.leftStick == (2048, 2048))
        XCTAssertTrue(report.rightStick == (2048, 2048))
    }

    func testUnpluggingReportsTheFailedCommand() {
        let controller = SimulatedController()
        controller.unplugAfter = 4
        XCTAssertThrowsError(try USBEnabler.sendInitSequence(over: controller, delay: 0)) { error in
            guard case EnablerError.commandFailed(index: 4, SimulatedController.Failure.unplugged) = error else {
                return XCTFail("\(error)")
            }
        }
    }

    func testAcceptsRumbleSetup() {
        XCTAssertNoThrow(try SimulatedController().send(Rumble.enableHaptics))
    }

    /// The "Never send" list in docs/commands.md, plus the console wake command.
    func testRejectsDangerousCommands() {
        let dangerous: [(UInt8, UInt8)] = [
            (0x0D, 0x01), (0x02, 0x02), (0x02, 0x03), (0x02, 0x05), (0x15, 0x01), (0x15, 0x03),
            (0x03, 0x07), (0x03, 0x08), (0x03, 0x09), (0x03, 0x01),
        ]
        for (command, subcommand) in dangerous {
            let bytes = [command, 0x91, 0x00, subcommand, 0, 0, 0, 0]
            XCTAssertThrowsError(try SimulatedController().send(bytes)) { error in
                guard case SimulatedController.Failure.notAllowed = error else { return XCTFail("\(error)") }
            }
        }
    }
}
