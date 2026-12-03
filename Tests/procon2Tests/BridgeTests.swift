import XCTest
@testable import procon2

final class BridgeTests: XCTestCase {
    func testEncodedReportRoundTrips() throws {
        let input = InputReport(buttons: [.a, .zl, .home, .c], leftStick: (0x123, 0x456),
                                rightStick: (0x789, 0xABC), raw: [])
        let encoded = Bridge.usbInputReport(input, counter: 7)
        XCTAssertEqual(encoded.count, 64)
        XCTAssertEqual(Array(encoded.prefix(2)), [0x09, 7])

        let decoded = try XCTUnwrap(InputReport.parse(payload: Array(encoded.dropFirst())))
        XCTAssertEqual(decoded.buttons, input.buttons)
        XCTAssertTrue(decoded.leftStick == input.leftStick)
        XCTAssertTrue(decoded.rightStick == input.rightStick)
    }

    func testNeutralReportReleasesEverything() throws {
        let encoded = Bridge.usbInputReport(.neutral, counter: 0)
        let decoded = try XCTUnwrap(InputReport.parse(payload: Array(encoded.dropFirst())))
        XCTAssertEqual(decoded.buttons, [])
        XCTAssertTrue(decoded.leftStick == (2048, 2048))
        XCTAssertTrue(decoded.rightStick == (2048, 2048))
    }
}
