import XCTest

final class LaunchSmokeTests: XCTestCase {
    @MainActor
    func testLaunchShowsCaptureFieldAndNoteList() {
        let app = XCUIApplication()
        app.launchArguments = CairnScreen.safeArguments
        app.launch()

        XCTAssertTrue(app.textFields["capture-field"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["note-list"].exists)
    }
}
