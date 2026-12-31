import XCTest

/// The walk through capture, search and Ask, on made-up notes. It is also what a
/// network trace watches (notes/privacy-on-device.md): with CAIRN_REAL_MODEL set
/// it asks the system model instead of the scripted one.
final class CaptureSearchAskTests: XCTestCase {
    @MainActor
    func testCaptureSearchAndAsk() throws {
        let environment = ProcessInfo.processInfo.environment
        let app = XCUIApplication()
        app.launchArguments = ["-cairn-store", "memory", "-cairn-seed-notes", "YES"]
        if environment["CAIRN_REAL_MODEL"] == nil {
            app.launchArguments += ["-cairn-scripted-model", "YES"]
        }
        if let audio = environment["CAIRN_VOICE_NOTE"] {
            app.launchArguments += ["-cairn-import-audio", audio]
        }
        if let library = environment["CAIRN_NETLOG_LIBRARY"], let log = environment["CAIRN_NETLOG"] {
            app.launchEnvironment = ["DYLD_INSERT_LIBRARIES": library, "NETLOG": log]
        }
        app.launch()

        let capture = app.textFields["capture-field"]
        XCTAssertTrue(capture.waitForExistence(timeout: 30))
        capture.tap()
        capture.typeText("The plumber is called Zebedee Quill\n")
        let row = app.descendants(matching: .any).matching(identifier: "note-row")
            .matching(NSPredicate(format: "label CONTAINS 'Zebedee'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))

        let search = app.searchFields.firstMatch
        app.reach(search)
        search.tap()
        search.typeText("plumber")
        XCTAssertTrue(app.element("search-hit").waitForExistence(timeout: 20))
        app.keepScreenshot("walk-search", in: self)
        app.closeSearch()

        app.tapControl("ask-tab")
        XCTAssertTrue(app.element("ask-field").waitForExistence(timeout: 10))
        guard environment["CAIRN_REAL_MODEL"] == nil else { return askTheRealModel(app) }
        app.element("ask-field").tap()
        app.element("ask-field").typeText("When is the boiler service?\n")
        let answer = app.element("answer-text")
        XCTAssertTrue(answer.waitForExistence(timeout: 30))
        // While it streams, what VoiceOver reads for it stays put.
        XCTAssertEqual(answer.label, "Answer is being generated.")
        let done = NSPredicate(format: "label != 'Answer is being generated.'")
        expectation(for: done, evaluatedWith: answer)
        waitForExpectations(timeout: 60)
        XCTAssertTrue(answer.label.contains("Thursday"), answer.label)
        app.keepScreenshot("walk-ask", in: self)
    }

    /// For a trace only: the simulator may not be able to run Apple's model, and
    /// what matters is that the request was made. Prints how it ended.
    @MainActor
    private func askTheRealModel(_ app: XCUIApplication) {
        app.element("ask-field").tap()
        app.element("ask-field").typeText("When is the boiler service?\n")
        let ended = app.descendants(matching: .any).matching(
            NSPredicate(format: "(identifier == 'answer-text' AND label != 'Answer is being generated.') OR identifier == 'ask-error'")
        ).firstMatch
        XCTAssertTrue(ended.waitForExistence(timeout: 120))
        print("WALK real model ended with \(ended.identifier): \(ended.label)")
        app.keepScreenshot("walk-ask-real", in: self)
    }
}
