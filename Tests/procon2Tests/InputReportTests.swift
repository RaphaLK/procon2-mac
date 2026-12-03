import XCTest
@testable import procon2

final class InputReportTests: XCTestCase {
    func testParsesUSBButtonsAndSticks() throws {
        // counter, constant, buttons (A, D-Up, GL), left (0x123, 0x456), right (0x789, 0xABC)
        let payload: [UInt8] = [0x00, 0x1F, 0x02, 0x08, 0x08, 0x23, 0x61, 0x45, 0x89, 0xC7, 0xAB]
        let report = try XCTUnwrap(InputReport.parse(payload: payload))

        XCTAssertEqual(report.buttons, [.a, .dpadUp, .gl])
        XCTAssertEqual(report.leftStick.x, 0x123)
        XCTAssertEqual(report.leftStick.y, 0x456)
        XCTAssertEqual(report.rightStick.x, 0x789)
        XCTAssertEqual(report.rightStick.y, 0xABC)
    }

    func testRejectsShortUSBReport() {
        XCTAssertNil(InputReport.parse(payload: [UInt8](repeating: 0, count: 10)))
    }

    func testTranslatesEveryBLEButton() throws {
        let expected: [(Int, SW2Buttons)] = [
            (0, .y), (1, .x), (2, .b), (3, .a), (6, .r), (7, .zr),
            (8, .minus), (9, .plus), (10, .rStick), (11, .lStick),
            (12, .home), (13, .capture), (14, .c),
            (16, .dpadDown), (17, .dpadUp), (18, .dpadRight), (19, .dpadLeft),
            (22, .l), (23, .zl), (24, .gr), (25, .gl),
        ]
        for (bit, button) in expected {
            var data = [UInt8](repeating: 0, count: 16)
            data[4 + bit / 8] = 1 << UInt8(bit % 8)
            let report = try XCTUnwrap(BLEController.translate(bleData: data))
            XCTAssertEqual(report.buttons, button, "BLE bit \(bit)")
        }
    }

    func testRejectsShortBLEReport() {
        XCTAssertNil(BLEController.translate(bleData: [UInt8](repeating: 0, count: 15)))
    }
}
