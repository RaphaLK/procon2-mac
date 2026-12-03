import XCTest
@testable import procon2

final class BLECommandTests: XCTestCase {
    func testSetLEDCommandBytes() {
        XCTAssertEqual(BLEController.setLEDCommand(0x0F),
                       [0x09, 0x91, 0x01, 0x07, 0x00, 0x08, 0x00, 0x00, 0x0F, 0, 0, 0, 0, 0, 0, 0])
    }
}
