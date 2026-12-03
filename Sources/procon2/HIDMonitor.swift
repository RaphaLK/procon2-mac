import Foundation
import IOKit.hid

/// Heap buffer for IOKit input report callbacks. IOKit keeps the raw pointer, so
/// it must stay valid for as long as the callback is registered.
final class ReportBuffer {
    let size = 512
    let pointer: UnsafeMutablePointer<UInt8>

    init() {
        pointer = .allocate(capacity: size)
        pointer.initialize(repeating: 0, count: size)
    }

    deinit { pointer.deallocate() }
}

/// Reads input reports from the (already enabled) controller via IOHIDManager
/// and prints a live decoded view — or a raw hex diff view for protocol work.
final class HIDMonitor {
    private let manager: IOHIDManager
    private var reportBuffers: [ReportBuffer] = []
    private var lastRaw: [UInt8] = []
    private let rawMode: Bool

    init(rawMode: Bool) {
        self.rawMode = rawMode
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    /// Returns true if a matching HID device is currently present.
    /// (Present ≠ enabled: the HID interface enumerates even before the init
    /// handshake — it just stays silent.)
    static func devicePresent() -> Bool {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatchingMultiple(manager, Self.matchingDicts as CFArray)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        let devices = physicalDevices(in: manager)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        return !devices.isEmpty
    }

    /// The bridge's virtual gamepad shares the real controller's VID/PID and
    /// differs only by serial number.
    static func isVirtual(_ device: IOHIDDevice) -> Bool {
        IOHIDDeviceGetProperty(device, kIOHIDSerialNumberKey as CFString) as? String
            == VirtualPadClient.serialNumber
    }

    static func physicalDevices(in manager: IOHIDManager) -> [IOHIDDevice] {
        ((IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []).filter { !isVirtual($0) }
    }

    /// Returns true if the controller is actually streaming input reports —
    /// the real test of whether the init handshake worked.
    static func receivesReports(timeout: TimeInterval) -> Bool {
        final class Flag { var gotReport = false }
        let flag = Flag()
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatchingMultiple(manager, Self.matchingDicts as CFArray)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        defer {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return false
        }

        let callback: IOHIDReportCallback = { context, _, _, _, _, _, _ in
            let flag = Unmanaged<Flag>.fromOpaque(context!).takeUnretainedValue()
            flag.gotReport = true
            CFRunLoopStop(CFRunLoopGetCurrent())
        }
        let flagPtr = Unmanaged.passUnretained(flag).toOpaque()
        let registered = physicalDevices(in: manager).map { ($0, ReportBuffer()) }
        for (device, buffer) in registered {
            IOHIDDeviceRegisterInputReportCallback(device, buffer.pointer, buffer.size, callback, flagPtr)
        }
        return withExtendedLifetime((registered, flag)) {
            CFRunLoopRunInMode(.defaultMode, timeout, false)
            for (device, buffer) in registered {
                IOHIDDeviceRegisterInputReportCallback(device, buffer.pointer, buffer.size, nil, nil)
            }
            return flag.gotReport
        }
    }

    static var matchingDicts: [[String: Int]] {
        ProCon2.ProductID.allCases.map {
            [kIOHIDVendorIDKey: ProCon2.vendorID, kIOHIDProductIDKey: $0.rawValue]
        }
    }

    func run() {
        IOHIDManagerSetDeviceMatchingMultiple(manager, Self.matchingDicts as CFArray)

        let deviceMatched: IOHIDDeviceCallback = { context, _, _, device in
            let monitor = Unmanaged<HIDMonitor>.fromOpaque(context!).takeUnretainedValue()
            monitor.attach(device: device)
        }

        let this = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, deviceMatched, this)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)

        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else {
            fail("IOHIDManagerOpen failed (0x\(String(UInt32(bitPattern: Int32(result)), radix: 16))).")
        }

        log("Waiting for controller input (Ctrl-C to stop)...")
        CFRunLoopRun()
    }

    private func attach(device: IOHIDDevice) {
        guard !Self.isVirtual(device) else { return }
        let product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? "controller"
        log("Reading from: \(product)")

        let inputCallback: IOHIDReportCallback = { context, _, _, _, reportID, report, reportLength in
            let monitor = Unmanaged<HIDMonitor>.fromOpaque(context!).takeUnretainedValue()
            let bytes = Array(UnsafeBufferPointer(start: report, count: reportLength))
            monitor.handle(reportID: reportID, payload: bytes)
        }

        let this = Unmanaged.passUnretained(self).toOpaque()
        let buffer = ReportBuffer()
        reportBuffers.append(buffer)
        IOHIDDeviceRegisterInputReportCallback(device, buffer.pointer, buffer.size, inputCallback, this)
    }

    private func handle(reportID: UInt32, payload: [UInt8]) {
        if rawMode {
            printRawDiff(reportID: reportID, payload: payload)
        } else if let report = InputReport.parse(payload: Array(payload.dropFirst())) {
            if calibration == nil {
                centerSamples.append(report)
                if centerSamples.count == 1 {
                    print("Calibrating stick centers — hands off the sticks for a second...")
                }
                if centerSamples.count >= 60 {
                    calibration = StickCalibration(idleSamples: centerSamples)
                    print("Calibrated. Live input:")
                }
                return
            }
            print("\r\u{1B}[K\(calibration!.summaryLine(for: report))", terminator: "")
            fflush(stdout)
        }
    }

    private var centerSamples: [InputReport] = []
    private var calibration: StickCalibration?

    /// Hex view that highlights bytes which changed since the last report —
    /// the fastest way to find where a button lives in the report.
    private func printRawDiff(reportID: UInt32, payload: [UInt8]) {
        guard payload != lastRaw else { return }
        let shown = min(payload.count, 32)
        var line = "id=\(String(format: "%02X", reportID)) "
        for i in 0..<shown {
            let hex = String(format: "%02X", payload[i])
            let changed = i < lastRaw.count && lastRaw[i] != payload[i]
            line += changed ? "\u{1B}[31;1m\(hex)\u{1B}[0m " : "\(hex) "
        }
        lastRaw = payload
        print(line)
    }
}
