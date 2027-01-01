import XCTest

/// Downloading, using and deleting a model from Advanced.
final class ModelWeightsUITests: XCTestCase {
    @MainActor
    func testDownloadCancelUseAndDelete() {
        let app = CairnScreen.modelWeights.open(["-cairn-weights-fixture", "YES"])
        app.reach(app.element("weights-blocked"))
        XCTAssertTrue(app.element("weights-blocked").label.contains("% of this device"))
        XCTAssertFalse(app.buttons["weights-download-made-up-large"].exists)

        app.reachUp(app.buttons["weights-download-made-up-a"])
        app.buttons["weights-download-made-up-a"].tap()
        XCTAssertTrue(app.element("weights-progress").waitForExistence(timeout: 5))
        app.keepScreenshot("weights-downloading", in: self)
        app.buttons["weights-cancel-made-up-a"].tap()
        XCTAssertTrue(app.buttons["weights-download-made-up-a"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.element("weights-progress").exists)

        app.buttons["weights-download-made-up-a"].tap()
        XCTAssertTrue(app.buttons["weights-delete-made-up-a"].waitForExistence(timeout: 30))
        XCTAssertEqual(app.element("weights-installed").label, "Downloaded, in use")
        app.keepScreenshot("weights-installed", in: self)

        app.deleteModel("made-up-a")
        XCTAssertTrue(app.element("weights-freed").waitForExistence(timeout: 5))
        XCTAssertTrue(app.element("weights-freed").label.contains("5 MB"), app.element("weights-freed").label)
        // Apple's model again, so the open models are no longer listed.
        let picker = app.element("backend-picker")
        XCTAssertTrue("\(picker.label) \(picker.value ?? "")".contains("Apple Intelligence"), picker.debugDescription)
        XCTAssertFalse(app.element("weights-row").exists)
        app.keepScreenshot("weights-deleted", in: self)
    }

    /// Downloads the real 4-bit model (980 MB) from Hugging Face through
    /// Background Assets: cancels once, relaunches Cairn midway, lets it
    /// finish in the background, and deletes the model. Off unless asked for:
    ///
    ///     TEST_RUNNER_CAIRN_REAL_DOWNLOAD=1 xcodebuild test … -only-testing:CairnUITests/ModelWeightsUITests/testRealDownload
    ///
    /// `TEST_RUNNER_CAIRN_KEEP_MODEL=1` leaves the model installed at the end.
    @MainActor
    func testRealDownload() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipIf(environment["CAIRN_REAL_DOWNLOAD"] == nil, "Set TEST_RUNNER_CAIRN_REAL_DOWNLOAD=1 to run it")
        let id = "qwen3-1.7b-4bit"
        let app = CairnScreen.modelWeights.open()
        let download = app.buttons["weights-download-\(id)"]
        let delete = app.buttons["weights-delete-\(id)"]
        app.reach(app.element("weights-row"))
        try XCTSkipIf(delete.waitForExistence(timeout: 3), "\(id) is already on this device. It is left alone.")

        app.startDownload(download)
        try app.waitForDownload(past: 0.05)
        app.buttons["weights-cancel-\(id)"].tap()
        XCTAssertTrue(download.waitForExistence(timeout: 20))
        log("cancelled")

        app.startDownload(download)
        try app.waitForDownload(past: 0.05)
        // Quickly from here: on a fast connection it takes ten seconds in all.
        let shareWhenClosed = app.downloadedShare
        log("closing Cairn at \(shareWhenClosed)")
        app.terminate()
        app.launch()
        let advanced = app.element("advanced-settings")
        XCTAssertTrue(advanced.waitForExistence(timeout: 30))
        advanced.tap()
        app.reach(app.element("weights-row"))
        // On a fast connection it can already be over.
        let goesOn = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier IN %@", ["weights-progress", "weights-checking", "weights-installed"])).firstMatch
        XCTAssertTrue(goesOn.waitForExistence(timeout: 10), "The download was lost")
        if goesOn.identifier == "weights-progress", let value = goesOn.value as? String,
           let percent = Double(value.filter { $0.isNumber || $0 == "." }) {
            XCTAssertGreaterThanOrEqual(percent / 100, shareWhenClosed - 0.1, "Only the parts under way may be lost")
        }
        log("relaunched: \(goesOn.identifier) \(goesOn.value ?? "")")
        XCUIDevice.shared.press(.home)
        log("Cairn is in the background")
        Thread.sleep(forTimeInterval: Double(environment["CAIRN_BACKGROUND_SECONDS"] ?? "") ?? 30)
        app.activate()
        app.reach(app.element("weights-row"))
        XCTAssertTrue(app.element("weights-installed").waitForExistence(timeout: 600), "Not installed")
        log("installed: \(app.element("weights-installed").label)")
        app.keepScreenshot("real-weights-installed", in: self)
        guard environment["CAIRN_KEEP_MODEL"] == nil else { return }

        app.deleteModel(id)
        XCTAssertTrue(app.element("weights-freed").waitForExistence(timeout: 20))
        log(app.element("weights-freed").label)
        XCTAssertTrue(app.element("weights-freed").label.contains("979"))
    }

    private func log(_ text: String) {
        print("WEIGHTS \(Date.now.formatted(date: .omitted, time: .standard)) \(text)")
    }
}

@MainActor
private extension XCUIApplication {
    /// Between 0 and 1, as VoiceOver reads it.
    var downloadedShare: Double {
        let value = element("weights-progress").value as? String ?? ""
        return (Double(value.filter { $0.isNumber || $0 == "." }) ?? 0) / 100
    }

    func waitForDownload(past share: Double) throws {
        XCTAssertTrue(element("weights-progress").waitForExistence(timeout: 20))
        let end = Date.now.addingTimeInterval(300)
        while downloadedShare < share {
            guard Date.now < end else { return XCTFail("Still at \(downloadedShare)") }
            Thread.sleep(forTimeInterval: 0.2)
        }
    }

    /// The progress takes room, and the list doesn't have the rows below the
    /// screen. So this makes sure that Cancel stays on it.
    func startDownload(_ button: XCUIElement) {
        reach(button)
        if button.frame.midY > frame.midY { swipeUp(velocity: .slow) }
        XCTAssertTrue(button.isHittable)
        button.tap()
    }

    func deleteModel(_ id: String) {
        reach(buttons["weights-delete-\(id)"])
        buttons["weights-delete-\(id)"].tap()
        let confirm = buttons["Delete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
    }

    /// `reach` scrolls down; this is the way back.
    func reachUp(_ element: XCUIElement) {
        for _ in 0..<6 where !element.isHittable { swipeDown(velocity: .slow) }
        XCTAssertTrue(element.isHittable, "Can't reach \(element)")
    }
}
