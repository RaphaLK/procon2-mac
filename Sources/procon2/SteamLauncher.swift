import AppKit

/// SDL game-controller mapping so Steam recognizes the enabled controller.
/// Button indices measured from hardware with `procon2 learn`:
/// b0=B b1=A b2=Y b3=X b4=R b5=ZR b6=+ b7=RStick b8-11=DPad(down,right,left,up)
/// b12=L b13=ZL b14=− b15=LStick b16=Home b17=Capture b18=GR b19=GL b20=C
/// The D-pad is plain buttons (the HID descriptor has no hat switch).
/// Nintendo sticks report up as the larger value, SDL as the smaller, hence `~`.
enum SteamLauncher {
    static let mappingBody =
        "Nintendo Switch 2 Pro Controller," +
        "a:b1,b:b0,x:b3,y:b2,back:b14,start:b6,guide:b16,misc1:b17," +
        "leftshoulder:b12,rightshoulder:b4,lefttrigger:b13,righttrigger:b5," +
        "leftstick:b15,rightstick:b7," +
        "dpup:b11,dpdown:b8,dpleft:b10,dpright:b9," +
        "leftx:a0,lefty:a1~,rightx:a2,righty:a3~," +
        "paddle1:b18,paddle2:b19,misc2:b20," +
        "platform:Mac OS X,"

    /// SDL encodes the device version into the GUID, so list each known one:
    /// 0x0001, 0x0101 and 0x0201 (also used by the virtual gamepad).
    static let sdlMapping = [
        "030000007e0500006920000001000000,\(mappingBody)",
        "030000007e0500006920000001010000,\(mappingBody)",
        "030000007e0500006920000001020000,\(mappingBody)",
    ].joined(separator: "\n")

    static let steamBinary = "/Applications/Steam.app/Contents/MacOS/steam_osx"

    /// The environment Steam is started with: the caller's, plus SDL settings.
    static func environment(from base: [String: String]) -> [String: String] {
        var env = base
        env["SDL_GAMECONTROLLERCONFIG"] = sdlMapping
        // On macOS 27, Apple's GameController framework reportedly claims this
        // controller without making it usable, and SDL skips claimed devices.
        // Turning that backend off makes SDL read the controller directly.
        env["SDL_JOYSTICK_MFI"] = "0"
        return env
    }

    static func launch() {
        guard FileManager.default.fileExists(atPath: steamBinary) else {
            fail("Steam not found at \(steamBinary). Install Steam first.")
        }

        // A running Steam ignores the new environment, so the mapping would be lost.
        let running = NSWorkspace.shared.runningApplications.contains {
            $0.executableURL?.lastPathComponent == "steam_osx"
        }
        if running {
            fail("Steam is already running. Quit it first, then run `procon2 steam` again.")
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: steamBinary)
        process.environment = environment(from: ProcessInfo.processInfo.environment)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            log("Steam launched with the ProCon 2 SDL mapping.")
        } catch {
            fail("Failed to launch Steam: \(error.localizedDescription)")
        }
    }
}
