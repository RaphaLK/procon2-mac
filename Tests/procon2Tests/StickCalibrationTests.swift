import XCTest
@testable import procon2

final class StickCalibrationTests: XCTestCase {
    private func report(_ x: Int, buttons: SW2Buttons = []) -> InputReport {
        InputReport(buttons: buttons, leftStick: (x, 2000), rightStick: (2048, 2048), raw: [])
    }

    func testCentersOnIdleAverageAndClampsFullTilt() {
        let calibration = StickCalibration(idleSamples: [report(2090), report(2110)])
        XCTAssertEqual(calibration.summaryLine(for: report(2100)), "L(+0.00,+0.00) R(+0.00,+0.00)  —")
        XCTAssertEqual(calibration.summaryLine(for: report(4095, buttons: .a)), "L(+1.00,+0.00) R(+0.00,+0.00)  A")
    }
}
