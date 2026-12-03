import Foundation

/// Single-line live display of controller input. Calibrates the stick centers
/// from the first reports it receives.
final class LiveInputView {
    private var samples: [InputReport] = []
    private var calibration: StickCalibration?

    func show(_ report: InputReport) {
        guard let calibration else {
            samples.append(report)
            if samples.count == 1 { print("Calibrating stick centers — hands off the sticks for a second...") }
            if samples.count >= 60 {
                calibration = StickCalibration(idleSamples: samples)
                print("Calibrated. Live input:")
            }
            return
        }
        print("\r\u{1B}[K\(calibration.summaryLine(for: report))", terminator: "")
        fflush(stdout)
    }
}
