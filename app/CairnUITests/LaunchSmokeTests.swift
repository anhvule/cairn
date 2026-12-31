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

final class BackendSettingTests: XCTestCase {
    /// The scripted model stays in use, but the choice itself must be kept.
    @MainActor
    func testChoosingABackendIsRememberedWithAScriptedModel() {
        let app = XCUIApplication()
        // No backend argument: it would hide what is stored.
        app.launchArguments = CairnScreen.safeArguments
        choose("MLX open model", in: app)
        XCTAssertTrue(app.element("weights-row").waitForExistence(timeout: 10))
        choose("Apple Intelligence", in: app)
        XCTAssertFalse(app.element("weights-row").exists)
    }

    /// Chooses in Advanced, and checks the choice after a relaunch.
    @MainActor
    private func choose(_ name: String, in app: XCUIApplication) {
        app.launch()
        app.tapControl("advanced-settings")
        app.element("backend-picker").tap()
        let option = app.buttons[name].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 10))
        option.tap()
        app.terminate()
        app.launch()
        app.tapControl("advanced-settings")
        let picker = app.element("backend-picker")
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        XCTAssertTrue("\(picker.label) \(picker.value ?? "")".contains(name), picker.debugDescription)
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
