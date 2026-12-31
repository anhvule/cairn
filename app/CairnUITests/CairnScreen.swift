import XCTest

/// Every screen in the app, and how a person gets to it.
enum CairnScreen: String, CaseIterable {
    case list, search, textNote, voiceNote, photoNote, record, scan
    case ask, advanced, modelWeights, benchmark, privacy

    /// Made-up notes in a memory store, and scripted answers: a UI test must
    /// never open the notes of whoever owns the device.
    static let safeArguments = [
        "-cairn-store", "memory", "-cairn-seed-notes", "YES", "-cairn-scripted-model", "YES",
    ]

    @MainActor
    func open(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = Self.safeArguments + extra
        if !extra.contains("-cairn.language-model-backend") {
            // Not what an earlier run may have stored.
            app.launchArguments += ["-cairn.language-model-backend", self == .modelWeights ? "mlx" : "system"]
        }
        app.launch()
        XCTAssertTrue(app.textFields["capture-field"].waitForExistence(timeout: 30))

        switch self {
        case .list:
            break
        case .search:
            let field = app.searchFields.firstMatch
            app.reach(field)
            field.tap()
            field.typeText("boiler\n")  // Return puts the keyboard away
            XCTAssertTrue(app.element("search-hit").waitForExistence(timeout: 10))
        case .textNote:
            app.tapRow(containing: "Boiler service")
        case .voiceNote:
            app.tapRow(containing: "Voice note")
        case .photoNote:
            app.tapRow(containing: "Photo note")
        case .record:
            app.tapControl("record-button")
            XCTAssertTrue(app.element("stop-button").waitForExistence(timeout: 10))
        case .scan:
            app.tapControl("scan-button")
        case .ask:
            app.tapControl("ask-tab")
            XCTAssertTrue(app.element("ask-field").waitForExistence(timeout: 10))
        case .advanced, .modelWeights:
            app.tapControl("advanced-settings")
        case .benchmark:
            app.tapControl("benchmark-tab")
        case .privacy:
            app.tapControl("privacy-tab")
        }
        // Halfway through a transition the audit sees faded, clipped text.
        Thread.sleep(forTimeInterval: 1.5)
        return app
    }
}

@MainActor
extension XCUIApplication {
    func element(_ identifier: String) -> XCUIElement {
        descendants(matching: .any)[identifier].firstMatch
    }

    /// A control that may have moved into the toolbar's More menu.
    func control(_ identifier: String) -> XCUIElement {
        let direct = element(identifier)
        guard !direct.exists, let label = Self.menuLabels[identifier] else { return direct }
        return buttons[label].firstMatch
    }

    /// In the More menu a button keeps its label but loses its identifier.
    private static let menuLabels = [
        "privacy-tab": "Privacy, what runs on your device", "advanced-settings": "Advanced",
        "benchmark-tab": "Benchmark", "scan-button": "Scan document",
        "photo-button": "Add photo note", "tag-filter": "Filter notes by tag",
    ]

    func openMoreMenu() {
        let more = navigationBars.buttons["More"].firstMatch
        if more.waitForExistence(timeout: 2) { more.tap() }
    }

    /// Scrolls until `element` can be tapped, as someone with large text would.
    func reach(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<12 where !canTap(element) {
            swipeUp(velocity: .slow)
        }
        XCTAssertTrue(canTap(element), "Can't reach \(element)", file: file, line: line)
    }

    /// Asks, and returns the answer once it is complete.
    @discardableResult
    func askAboutTheBoiler(timeout: TimeInterval = 60) -> XCUIElement {
        let question = element("ask-field")
        question.tap()
        question.typeText("When is the boiler service?\n")
        let answer = element("answer-text")
        XCTAssertTrue(answer.waitForExistence(timeout: timeout), "No answer")
        let done = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != 'Answer is being generated.'"), object: answer)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: timeout), .completed)
        return answer
    }

    func closeSearch() {
        let close = buttons.matching(NSPredicate(format: "label ==[c] 'close'")).firstMatch
        if close.exists { close.tap() }
    }

    /// A row under the floating search bar counts as hittable, but a tap on it
    /// goes to the bar.
    private func canTap(_ element: XCUIElement) -> Bool {
        guard element.exists, element.isHittable else { return false }
        let bar = searchFields.firstMatch
        return !bar.exists || element.elementType == .searchField || element.frame.midY < bar.frame.minY
    }

    func tapControl(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        if !element(identifier).waitForExistence(timeout: 5) { openMoreMenu() }
        let control = control(identifier)
        XCTAssertTrue(control.waitForExistence(timeout: 10), "No \(identifier)", file: file, line: line)
        reach(control, file: file, line: line)
        control.tap()
    }

    func tapRow(containing text: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = descendants(matching: .any).matching(identifier: "note-row")
            .matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        reach(row, file: file, line: line)
        row.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 10), file: file, line: line)
    }

    /// Attaches a screenshot, and saves it where CAIRN_SCREENSHOTS says, if set.
    func keepScreenshot(_ name: String, in test: XCTestCase) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        test.add(attachment)
        if let folder = ProcessInfo.processInfo.environment["CAIRN_SCREENSHOTS"] {
            try? shot.pngRepresentation.write(to: URL(filePath: folder).appending(path: "\(name).png"))
        }
    }
}
