import Foundation
import CoreBluetooth

/// Bluetooth LE client for Switch 2 controllers. The controller advertises a
/// custom Nintendo GATT service; input arrives as notifications, commands go
/// to the writable characteristic. (Protocol: Nohzockt/Switch2-Controllers.)
final class BLEController: NSObject {
    static let nintendoService = CBUUID(string: "AB7DE9BE-89FE-49AD-828F-118F09DF7FD0")
    // Channel mapping from BlueRetro's ATT handles (sw2.h), aligned with the
    // controller's characteristic declaration order:
    //   0x000A input reports   → AB7DE9BE-…-7FD2   (notify)
    //   0x0012 rumble OUT      → CC483F51-…-B05    (write-no-rsp)
    //   0x0014 command channel → 649D4AC9-…-F005   (write-no-rsp)
    //   0x0016 rumble+command  → 3DACBC7E-…-B379   (write-no-rsp)
    //   0x001A command ACKs    → C765A961-…-836A   (notify)
    static let inputCharUUID = CBUUID(string: "AB7DE9BE-89FE-49AD-828F-118F09DF7FD2")
    static let rumbleCharUUID = CBUUID(string: "CC483F51-9258-427D-A939-630C31F72B05")
    static let commandChar = CBUUID(string: "649D4AC9-8EB7-4E6C-AF44-1EA54FE5F005")
    static let rumbleCmdCharUUID = CBUUID(string: "3DACBC7E-6955-40B5-8EAF-6F9809E8B379")
    static let ackCharUUID = CBUUID(string: "C765A961-D9D8-4D36-A20A-5315B111836A")

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var inputChar: CBCharacteristic?
    private var outputChar: CBCharacteristic?
    private var rumbleChar: CBCharacteristic?
    private var onReport: (([UInt8]) -> Void)?
    private var onReady: (() -> Void)?
    private var ignoredPeripherals: Set<UUID> = []
    private var setupTimeout: DispatchWorkItem?
    /// Called whenever an established or pending connection is lost.
    var onDisconnect: (() -> Void)?
    /// Called with frames from any non-input notify characteristic (ACKs etc.),
    /// tagged with a short UUID prefix so channels can be told apart.
    var onCommandResponse: ((String, [UInt8]) -> Void)?

    /// BLE input notification layout (differs from USB!):
    ///   [4..7]  button field, little-endian u32, BLE bit order
    ///   [10..15] sticks, packed 12-bit
    /// BLE button bits: 0=Y 1=X 2=B 3=A 6=R 7=ZR 8=− 9=+ 10=RStick 11=LStick
    ///   12=Home 13=Capture 14=C 16=Down 17=Up 18=Right 19=Left 22=L 23=ZL 24=GR 25=GL
    static func translate(bleData data: [UInt8]) -> InputReport? {
        guard data.count >= 16 else { return nil }
        let bits = UInt32(data[4]) | UInt32(data[5]) << 8 | UInt32(data[6]) << 16 | UInt32(data[7]) << 24

        // Map BLE bit positions onto the USB SW2Buttons flags so the rest of
        // the pipeline (display, virtual device) speaks one language.
        let pairs: [(Int, SW2Buttons)] = [
            (0, .y), (1, .x), (2, .b), (3, .a), (6, .r), (7, .zr),
            (8, .minus), (9, .plus), (10, .rStick), (11, .lStick),
            (12, .home), (13, .capture), (14, .c),
            (16, .dpadDown), (17, .dpadUp), (18, .dpadRight), (19, .dpadLeft),
            (22, .l), (23, .zl), (24, .gr), (25, .gl),
        ]
        var buttons = SW2Buttons()
        for (bit, flag) in pairs where bits & (1 << UInt32(bit)) != 0 {
            buttons.insert(flag)
        }

        let lx = Int(data[10]) | (Int(data[11] & 0x0F) << 8)
        let ly = Int(data[11] >> 4) | (Int(data[12]) << 4)
        let rx = Int(data[13]) | (Int(data[14] & 0x0F) << 8)
        let ry = Int(data[14] >> 4) | (Int(data[15]) << 4)

        return InputReport(buttons: buttons, leftStick: (lx, ly), rightStick: (rx, ry), raw: data)
    }

    func start(onReady: (() -> Void)? = nil, onReport: @escaping ([UInt8]) -> Void) {
        self.onReport = onReport
        self.onReady = onReady
        central = CBCentralManager(delegate: self, queue: nil)
    }

    /// Send a command to the controller's command channel.
    func send(_ bytes: [UInt8]) {
        guard let peripheral, let outputChar else { return }
        let type: CBCharacteristicWriteType =
            outputChar.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        peripheral.writeValue(Data(bytes), for: outputChar, type: type)
    }

    /// Send a rumble output frame (LRA ops) to the rumble channel.
    func sendRumble(_ bytes: [UInt8]) {
        guard let peripheral, let rumbleChar else { return }
        peripheral.writeValue(Data(bytes), for: rumbleChar, type: .withoutResponse)
    }

    private func scan() {
        guard central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: nil, options: nil)
    }

    private func resetConnection() {
        setupTimeout?.cancel()
        setupTimeout = nil
        peripheral = nil
        inputChar = nil
        outputChar = nil
        rumbleChar = nil
        onDisconnect?()
    }

    /// Drop a connection that can't be used and look for another controller.
    private func abandon(_ peripheral: CBPeripheral, ignore: Bool, reason: String) {
        log("\(reason) — rescanning...")
        if ignore { ignoredPeripherals.insert(peripheral.identifier) }
        central.cancelPeripheralConnection(peripheral)
        resetConnection()
        scan()
    }
}

extension BLEController: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            log("Bluetooth is on — scanning for the controller...")
            log("(Put it in pairing mode: hold the small sync button on top until the LEDs sweep.)")
            scan()
        case .unauthorized:
            fail("Bluetooth permission denied. Allow it in System Settings → Privacy & Security → Bluetooth.")
        case .poweredOff:
            log("Bluetooth is OFF — turn it on in Control Center; scan will start automatically.")
            resetConnection()
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard self.peripheral == nil, !ignoredPeripherals.contains(peripheral.identifier) else { return }
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? peripheral.name ?? ""
        var isController = ["pro controller", "joy-con", "nintendo"].contains { name.lowercased().contains($0) }

        if !isController,
           let mfg = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
           mfg.count >= 6, mfg[4] == 0x03, mfg[5] == 0x7E {
            isController = true // Nintendo vendor signature in manufacturer data
        }
        guard isController else { return }

        log("Found: \(name.isEmpty ? "Nintendo controller" : name) (RSSI \(RSSI))")
        central.stopScan()
        self.peripheral = peripheral
        peripheral.delegate = self
        central.connect(peripheral, options: nil)

        // CoreBluetooth connection attempts never time out on their own.
        let timeout = DispatchWorkItem { [weak self] in
            self?.abandon(peripheral, ignore: false, reason: "Connection timed out")
        }
        setupTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: timeout)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("Connected — discovering services...")
        peripheral.discoverServices([Self.nintendoService])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        guard peripheral == self.peripheral else { return } // already abandoned
        log("Controller disconnected" + (error.map { " (\($0.localizedDescription))" } ?? "") + " — rescanning...")
        resetConnection()
        scan()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral == self.peripheral else { return }
        log("Connect failed (\(error?.localizedDescription ?? "unknown")) — rescanning...")
        resetConnection()
        scan()
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.nintendoService }) else {
            abandon(peripheral, ignore: error == nil, reason: "Not a Switch 2 controller (no Nintendo service)")
            return
        }
        peripheral.discoverCharacteristics(nil, for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        let chars = service.characteristics ?? []
        for char in chars {
            let props = [
                char.properties.contains(.notify) ? "notify" : nil,
                char.properties.contains(.write) ? "write" : nil,
                char.properties.contains(.writeWithoutResponse) ? "write-no-rsp" : nil,
                char.properties.contains(.read) ? "read" : nil,
            ].compactMap { $0 }.joined(separator: ",")
            log("  characteristic \(char.uuid.uuidString) [\(props)]")
        }

        inputChar = chars.first { $0.uuid == Self.inputCharUUID }
            ?? chars.first { $0.properties.contains(.notify) }
        outputChar = chars.first { $0.uuid == Self.commandChar }
        rumbleChar = chars.first { $0.uuid == Self.rumbleCharUUID }

        guard inputChar != nil else {
            abandon(peripheral, ignore: error == nil, reason: "No notify characteristic in the Nintendo service")
            return
        }
        setupTimeout?.cancel()
        setupTimeout = nil
        // Subscribe to everything that can notify — ACKs included.
        for char in chars where char.properties.contains(.notify) {
            peripheral.setNotifyValue(true, for: char)
        }
        if let outputChar {
            log("Command channel: \(outputChar.uuid.uuidString)")
        }
        log("Subscribed to input — wireless link is up.")
        onReady?()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard let data = characteristic.value else { return }
        if characteristic == inputChar {
            onReport?([UInt8](data))
        } else {
            onCommandResponse?(String(characteristic.uuid.uuidString.prefix(8)), [UInt8](data))
        }
    }
}
