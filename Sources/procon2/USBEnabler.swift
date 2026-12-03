import Foundation
import IOUSBHost
import IOKit

enum EnablerError: Error, CustomStringConvertible {
    case deviceNotFound
    case interfaceOpenFailed(underlying: Error)
    case noBulkOutEndpoint
    case commandFailed(index: Int, underlying: Error)

    var description: String {
        switch self {
        case .deviceNotFound:
            return "Controller not found. Is it connected via USB-C and awake? (Press a button.)"
        case .interfaceOpenFailed(let e):
            return "Could not open the controller's USB interface: \(e.localizedDescription)\n" +
                   "If this says 'not permitted' or 'exclusive access', try running with sudo."
        case .noBulkOutEndpoint:
            return "Could not find the bulk OUT endpoint on interface \(ProCon2.vendorInterfaceNumber)."
        case .commandFailed(let i, let e):
            return "Init command \(i + 1)/\(ProCon2.initCommands.count) failed: \(e.localizedDescription)"
        }
    }
}

/// Where commands go: the controller's USB pipes, or a simulated one in tests.
protocol CommandPipe {
    /// Returns the number of bytes sent.
    func send(_ command: [UInt8]) throws -> Int
    func readReply() -> [UInt8]?
}

private struct USBCommandPipe: CommandPipe {
    let outPipe: IOUSBHostPipe
    let inPipe: IOUSBHostPipe?

    func send(_ command: [UInt8]) throws -> Int {
        let data = NSMutableData(bytes: command, length: command.count)
        var transferred: UInt = 0
        try outPipe.__sendIORequest(with: data, bytesTransferred: &transferred, completionTimeout: 1.0)
        return Int(transferred)
    }

    func readReply() -> [UInt8]? {
        guard let inPipe else { return nil }
        let response = NSMutableData(length: 64)!
        var got: UInt = 0
        try? inPipe.__sendIORequest(with: response, bytesTransferred: &got, completionTimeout: 0.1)
        return got > 0 ? [UInt8](response.prefix(Int(got))) : nil
    }
}

/// Sends the reverse-engineered init sequence over the controller's
/// vendor-specific USB interface, switching it into HID reporting mode.
final class USBEnabler {

    struct FoundDevice {
        let service: io_service_t
        let productID: ProCon2.ProductID
    }

    /// Look for any known Switch 2 controller's vendor interface in the IO registry.
    /// Note: Apple's `createMatchingDictionary` puts idVendor/idProduct at the top
    /// level, which no longer matches from userspace — `IOPropertyMatch` does.
    func findDevice() -> FoundDevice? {
        for pid in ProCon2.ProductID.allCases {
            let matching = IOServiceMatching("IOUSBHostInterface") as NSMutableDictionary
            matching["IOPropertyMatch"] = [
                "idVendor": ProCon2.vendorID,
                "idProduct": pid.rawValue,
                "bInterfaceNumber": ProCon2.vendorInterfaceNumber,
            ]
            let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
            if service != 0 {
                return FoundDevice(service: service, productID: pid)
            }
        }
        return nil
    }

    /// Send a single raw command over the vendor bulk pipe.
    func sendRawCommand(_ command: [UInt8]) throws -> Bool {
        guard let found = findDevice() else { throw EnablerError.deviceNotFound }
        let interface = try openInterface(found)
        defer { interface.destroy() }
        let (outAddress, _) = try bulkEndpointAddresses(of: interface)
        let outPipe = try interface.copyPipe(withAddress: Int(outAddress))
        _ = try USBCommandPipe(outPipe: outPipe, inPipe: nil).send(command)
        return true
    }

    private func openInterface(_ found: FoundDevice) throws -> IOUSBHostInterface {
        do {
            return try IOUSBHostInterface(__ioService: found.service,
                                          options: [],
                                          queue: nil,
                                          interestHandler: nil)
        } catch {
            throw EnablerError.interfaceOpenFailed(underlying: error)
        }
    }

    /// Send the full init sequence. Returns the product ID that was enabled.
    func enable(verbose: Bool = false) throws -> ProCon2.ProductID {
        guard let found = findDevice() else {
            throw EnablerError.deviceNotFound
        }
        log("Found \(found.productID.name) (PID 0x\(String(found.productID.rawValue, radix: 16, uppercase: true)))")

        let interface = try openInterface(found)
        defer { interface.destroy() }

        let (outAddress, inAddress) = try bulkEndpointAddresses(of: interface)
        let outPipe = try interface.copyPipe(withAddress: Int(outAddress))
        let inPipe: IOUSBHostPipe? = inAddress.flatMap { try? interface.copyPipe(withAddress: Int($0)) }

        log("Bulk OUT endpoint 0x\(String(outAddress, radix: 16))" +
            (inAddress.map { ", bulk IN endpoint 0x\(String($0, radix: 16))" } ?? ""))
        try Self.sendInitSequence(over: USBCommandPipe(outPipe: outPipe, inPipe: inPipe), verbose: verbose)
        return found.productID
    }

    static func sendInitSequence(over pipe: CommandPipe, verbose: Bool = false,
                                 delay: TimeInterval = 0.05) throws {
        log("Sending \(ProCon2.initCommands.count) initialization commands...")

        for (i, command) in ProCon2.initCommands.enumerated() {
            let sent: Int
            do {
                sent = try pipe.send(command)
            } catch {
                throw EnablerError.commandFailed(index: i, underlying: error)
            }

            // Drain the controller's reply (ignored, but keeps the pipe clean).
            let reply = pipe.readReply()
            if verbose, let reply {
                let bytes = reply.map { String(format: "%02X", $0) }.joined(separator: " ")
                log("  cmd \(i + 1) → reply [\(reply.count)B] \(bytes)")
            } else if verbose {
                log("  cmd \(i + 1) sent (\(sent)B), no reply")
            }
            Thread.sleep(forTimeInterval: delay)
        }

        log("Initialization sequence complete.")
    }

    /// Walk the raw configuration descriptor to find the bulk endpoints of the
    /// vendor interface. Manual walk avoids depending on descriptor helper APIs.
    private func bulkEndpointAddresses(of interface: IOUSBHostInterface) throws -> (out: UInt8, in: UInt8?) {
        let cfg = interface.configurationDescriptor
        let total = Int(cfg.pointee.wTotalLength)
        let bytes = UnsafeRawBufferPointer(start: UnsafeRawPointer(cfg), count: total)

        var outAddr: UInt8?
        var inAddr: UInt8?
        var inTargetInterface = false
        var i = 0
        while i + 2 <= total {
            let length = Int(bytes[i])
            if length < 2 { break }
            let type = bytes[i + 1]
            if type == 0x04, i + 3 <= total { // interface descriptor
                inTargetInterface = bytes[i + 2] == UInt8(ProCon2.vendorInterfaceNumber)
            } else if type == 0x05, inTargetInterface, i + 4 <= total { // endpoint descriptor
                let address = bytes[i + 2]
                let isBulk = (bytes[i + 3] & 0x03) == 0x02
                if isBulk {
                    if address & 0x80 != 0 { inAddr = address } else { outAddr = address }
                }
            }
            i += length
        }

        guard let out = outAddr else { throw EnablerError.noBulkOutEndpoint }
        return (out, inAddr)
    }
}
