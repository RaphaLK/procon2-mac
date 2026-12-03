import Foundation

/// Button bit assignments in the USB HID report's button field
/// (payload bytes 2–4, little-endian). Measured directly from hardware with
/// `procon2 learn` — this differs from the Bluetooth LE bit layout!
struct SW2Buttons: OptionSet {
    let rawValue: UInt32

    // payload byte 2
    static let b        = SW2Buttons(rawValue: 1 << 0)
    static let a        = SW2Buttons(rawValue: 1 << 1)
    static let y        = SW2Buttons(rawValue: 1 << 2)
    static let x        = SW2Buttons(rawValue: 1 << 3)
    static let r        = SW2Buttons(rawValue: 1 << 4)
    static let zr       = SW2Buttons(rawValue: 1 << 5)
    static let plus     = SW2Buttons(rawValue: 1 << 6)
    static let rStick   = SW2Buttons(rawValue: 1 << 7)
    // payload byte 3
    static let dpadDown = SW2Buttons(rawValue: 1 << 8)
    static let dpadRight = SW2Buttons(rawValue: 1 << 9)
    static let dpadLeft = SW2Buttons(rawValue: 1 << 10)
    static let dpadUp   = SW2Buttons(rawValue: 1 << 11)
    static let l        = SW2Buttons(rawValue: 1 << 12)
    static let zl       = SW2Buttons(rawValue: 1 << 13)
    static let minus    = SW2Buttons(rawValue: 1 << 14)
    static let lStick   = SW2Buttons(rawValue: 1 << 15)
    // payload byte 4
    static let home     = SW2Buttons(rawValue: 1 << 16)
    static let capture  = SW2Buttons(rawValue: 1 << 17)
    static let gr       = SW2Buttons(rawValue: 1 << 18)
    static let gl       = SW2Buttons(rawValue: 1 << 19)
    static let c        = SW2Buttons(rawValue: 1 << 20)

    static let names: [(SW2Buttons, String)] = [
        (.a, "A"), (.b, "B"), (.x, "X"), (.y, "Y"),
        (.l, "L"), (.r, "R"), (.zl, "ZL"), (.zr, "ZR"),
        (.minus, "−"), (.plus, "+"), (.home, "Home"), (.capture, "Capture"), (.c, "C"),
        (.lStick, "LStick"), (.rStick, "RStick"),
        (.dpadUp, "↑"), (.dpadDown, "↓"), (.dpadLeft, "←"), (.dpadRight, "→"),
        (.gl, "GL"), (.gr, "GR"),
    ]

    var pressedNames: [String] {
        Self.names.filter { contains($0.0) }.map { $0.1 }
    }
}

/// A decoded controller input report.
struct InputReport {
    let buttons: SW2Buttons
    let leftStick: (x: Int, y: Int)   // 12-bit, center ≈ 2048
    let rightStick: (x: Int, y: Int)
    let raw: [UInt8]

    /// Nothing pressed, sticks centered.
    static let neutral = InputReport(buttons: [], leftStick: (2048, 2048), rightStick: (2048, 2048), raw: [])

    /// Parse a USB HID input report payload (report-ID byte already stripped).
    ///
    /// Layout (payload offsets, measured on hardware):
    ///   [0]     frame counter
    ///   [2..4]  button field, little-endian, including the GL/GR paddles
    ///   [5..7]  left stick, packed 12-bit x/y
    ///   [8..10] right stick, packed 12-bit x/y
    static func parse(payload: [UInt8]) -> InputReport? {
        guard payload.count >= 11 else { return nil }

        let buttonBits = UInt32(payload[2])
            | UInt32(payload[3]) << 8
            | UInt32(payload[4]) << 16

        return InputReport(
            buttons: SW2Buttons(rawValue: buttonBits),
            leftStick: unpackStick(payload, at: 5),
            rightStick: unpackStick(payload, at: 8),
            raw: payload
        )
    }

    /// BLE input notification layout (differs from USB!):
    ///   [4..7]  button field, little-endian u32, BLE bit order
    ///   [10..15] sticks, packed 12-bit
    /// BLE button bits: 0=Y 1=X 2=B 3=A 6=R 7=ZR 8=− 9=+ 10=RStick 11=LStick
    ///   12=Home 13=Capture 14=C 16=Down 17=Up 18=Right 19=Left 22=L 23=ZL 24=GR 25=GL
    static func parse(bleData data: [UInt8]) -> InputReport? {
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

        return InputReport(
            buttons: buttons,
            leftStick: unpackStick(data, at: 10),
            rightStick: unpackStick(data, at: 13),
            raw: data
        )
    }

    /// Sticks are two 12-bit values packed into three bytes, on USB and BLE alike.
    private static func unpackStick(_ data: [UInt8], at i: Int) -> (x: Int, y: Int) {
        (x: Int(data[i]) | (Int(data[i + 1] & 0x0F) << 8),
         y: Int(data[i + 1] >> 4) | (Int(data[i + 2]) << 4))
    }

    static func packStick(_ stick: (x: Int, y: Int), into buf: inout [UInt8], at i: Int) {
        let x = UInt16(clamping: stick.x) & 0x0FFF
        let y = UInt16(clamping: stick.y) & 0x0FFF
        buf[i] = UInt8(x & 0xFF)
        buf[i + 1] = UInt8((x >> 8) | ((y & 0x0F) << 4))
        buf[i + 2] = UInt8(y >> 4)
    }

    var summaryLine: String {
        let names = buttons.pressedNames
        let buttonText = names.isEmpty ? "—" : names.joined(separator: " ")
        return String(
            format: "L(%4d,%4d) R(%4d,%4d)  %@",
            leftStick.x, leftStick.y, rightStick.x, rightStick.y, buttonText
        )
    }
}
