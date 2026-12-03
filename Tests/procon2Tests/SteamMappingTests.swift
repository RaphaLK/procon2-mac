import XCTest
@testable import procon2

final class SteamMappingTests: XCTestCase {
    func testInvertsVerticalAxes() {
        XCTAssertTrue(SteamLauncher.mappingBody.contains("lefty:a1~,"))
        XCTAssertTrue(SteamLauncher.mappingBody.contains("righty:a3~,"))
    }

    func testCoversEveryKnownDeviceVersion() {
        let guids = SteamLauncher.sdlMapping.split(separator: "\n").map { $0.prefix(32) }
        XCTAssertEqual(guids, [
            "030000007e0500006920000001000000",
            "030000007e0500006920000001010000",
            "030000007e0500006920000001020000",
        ])
    }

    func testBindsEachButtonOnce() {
        let buttons = SteamLauncher.mappingBody.split(separator: ",")
            .compactMap { $0.split(separator: ":").last }
            .filter { $0.hasPrefix("b") }
            .compactMap { Int($0.dropFirst()) }
        XCTAssertEqual(buttons.sorted(), Array(0...20))
    }

    func testEnvironmentAddsMappingAndKeepsExistingValues() {
        let env = SteamLauncher.environment(from: ["HOME": "/Users/test"])
        XCTAssertEqual(env["HOME"], "/Users/test")
        XCTAssertEqual(env["SDL_GAMECONTROLLERCONFIG"], SteamLauncher.sdlMapping)
    }

    func testEnvironmentTurnsOffGameControllerBackend() {
        let env = SteamLauncher.environment(from: ["SDL_JOYSTICK_MFI": "1"])
        XCTAssertEqual(env["SDL_JOYSTICK_MFI"], "0")
    }
}
