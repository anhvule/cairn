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

final class EmbedderSettingTests: XCTestCase {
    @MainActor
    func testChoosingCoreAIWithoutTheModelSaysTheFileIsMissing() {
        let app = XCUIApplication()
        // Overrides the stored choice for this launch only.
        app.launchArguments = CairnScreen.safeArguments + ["-cairn.embedder-choice", "core-ai-sentence"]
        app.launch()

        XCTAssertTrue(app.buttons["advanced-settings"].waitForExistence(timeout: 10))
        app.buttons["advanced-settings"].tap()

        let problem = app.staticTexts["embedder-problem"]
        XCTAssertTrue(problem.waitForExistence(timeout: 10))
        XCTAssertTrue(problem.label.contains("sentence.aimodel is missing"), problem.label)
    }
}

final class ScriptedBenchmarkTests: XCTestCase {
    /// MLX never runs on a simulator, so this fails if the screen asks the real
    /// model. Other tests would then pass or fail with the state of Apple's model.
    @MainActor
    func testScriptedModelDoesNotNeedARealOne() {
        let app = CairnScreen.benchmark.open(["-cairn.language-model-backend", "mlx"])
        let suite = app.buttons["Run suite (3 passes)"]
        XCTAssertTrue(suite.waitForExistence(timeout: 10))
        XCTAssertTrue(suite.isEnabled)
    }
}
