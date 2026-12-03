import XCTest
@testable import procon2

final class InitCommandTests: XCTestCase {
    func testCommandLengthsMatchDeclaredPayload() {
        for command in ProCon2.initCommands + [Rumble.enableHaptics] {
            XCTAssertEqual(command.count, 8 + Int(command[5]), "\(command)")
        }
    }

    func testInitNeverTouchesPairing() {
        XCTAssertFalse(ProCon2.initCommands.contains { $0[0] == 0x15 })
        XCTAssertFalse(ProCon2.initCommands.contains { $0[0] == 0x03 && (0x07...0x09).contains($0[3]) })
    }
}
