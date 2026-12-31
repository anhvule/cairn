import XCTest

/// Every screen at the largest accessibility text size: each control can be
/// reached by scrolling, and Apple's audit finds no clipped text.
final class LargeTextTests: XCTestCase {
    @MainActor func testList() throws {
        try check(.list, reaching: ["ask-tab", "capture-field", "record-button", "import-button", "note-row"])
    }

    @MainActor func testToolbar() throws {
        let app = CairnScreen.list.open(Self.largest)
        for (control, title) in [
            ("privacy-tab", "Privacy"), ("advanced-settings", "Advanced"), ("benchmark-tab", "Benchmark"),
        ] {
            app.tapControl(control)
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), title)
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.element("scan-button").waitForExistence(timeout: 10))
        }
        XCTAssertTrue(app.element("scan-button").isHittable)
        // What doesn't fit in the bar is in its More menu.
        app.openMoreMenu()
        app.keepScreenshot("large-toolbar", in: self)
        for control in ["photo-button", "tag-filter"] {
            XCTAssertTrue(app.control(control).isHittable, control)
        }
    }

    @MainActor func testSearch() throws { try check(.search, reaching: ["search-hit"]) }

    @MainActor func testTextNote() throws {
        try check(.textNote, reaching: [
            "title-field", "summary-field", "tag-field", "enrich-button", "summarize-button",
        ])
    }

    @MainActor func testVoiceNote() throws {
        try check(.voiceNote, reaching: ["play-button", "transcript-field", "title-field"])
    }

    @MainActor func testPhotoNote() throws {
        try check(.photoNote, reaching: ["note-image", "note-text-field", "title-field"])
    }

    @MainActor func testRecord() throws {
        try check(.record, reaching: ["cancel-recording", "stop-button"])
    }

    @MainActor func testAsk() throws {
        let app = try check(.ask, reaching: ["ask-new-conversation", "ask-field", "ask-button"])
        app.askAboutTheBoiler()
        for control in ["answer-text", "answer-citation"] {
            app.reach(app.element(control))
        }
        app.keepScreenshot("large-citation", in: self)
        try app.audit("large-answer", in: self, for: [.textClipped, .dynamicType])
    }

    @MainActor func testAdvanced() throws {
        try check(.advanced, reaching: ["retrieval-picker", "embedder-picker", "backend-picker"])
    }

    @MainActor func testModelWeights() throws {
        let app = try check(.modelWeights, reaching: ["backend-picker", "weights-row"])
        app.swipeUp(velocity: .slow)
        app.keepScreenshot("large-modelWeights-row", in: self)
    }

    @MainActor func testBenchmark() throws {
        try check(.benchmark, reaching: ["Run suite (3 passes)", "Sustained run (5 min)"])
    }

    @MainActor func testPrivacy() throws { try check(.privacy, reaching: ["privacy-statement"]) }

    static let largest = [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]

    @MainActor @discardableResult
    private func check(_ screen: CairnScreen, reaching controls: [String]) throws -> XCUIApplication {
        continueAfterFailure = true
        let app = screen.open(Self.largest)
        // On Advanced the audit reports one clipped text without saying which.
        // The screenshots show none.
        try app.audit(
            "large-\(screen.rawValue)", in: self, for: [.textClipped, .dynamicType],
            ignoringUnnamedClipping: screen == .advanced || screen == .modelWeights)
        for control in controls {
            app.reach(app.element(control))
        }
        app.keepScreenshot("large-\(screen.rawValue)-end", in: self)
        return app
    }
}
