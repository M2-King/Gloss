import UIKit
import XCTest

/// Helpers for the screenshot job: turn the simulator to landscape (the iPad
/// design is landscape) or back to portrait. The orientation stays after the
/// test ends, so the script's next captures use it.
final class DeviceOrientation: XCTestCase {
    @MainActor
    func testLandscape() {
        rotate(to: .landscapeLeft)
    }

    @MainActor
    func testPortrait() {
        rotate(to: .portrait)
    }

    @MainActor
    private func rotate(to orientation: UIDeviceOrientation) {
        let app = XCUIApplication()
        app.launchArguments = ["-screen", "today", "-appearance", "light"]
        app.launch()
        XCUIDevice.shared.orientation = orientation
        sleep(3)
        XCTAssertEqual(XCUIDevice.shared.orientation, orientation)
    }
}
