import XCTest

/// Apple's accessibility audit on every screen, with made-up notes.
final class AccessibilityAuditTests: XCTestCase {
    @MainActor func testList() throws { try audit(.list) }
    @MainActor func testSearch() throws { try audit(.search) }
    @MainActor func testTextNote() throws { try audit(.textNote) }
    @MainActor func testVoiceNote() throws { try audit(.voiceNote) }
    @MainActor func testPhotoNote() throws { try audit(.photoNote) }
    @MainActor func testRecord() throws { try audit(.record) }
    @MainActor func testAsk() throws {
        let app = CairnScreen.ask.open()
        app.askAboutTheBoiler()
        try app.audit("audit-ask", in: self, for: Self.types)
    }

    @MainActor func testMoreMenu() throws {
        let app = CairnScreen.list.open()
        app.openMoreMenu()
        try app.audit("audit-more-menu", in: self, for: Self.types)
    }

    @MainActor func testAdvanced() throws { try audit(.advanced) }
    @MainActor func testModelWeights() throws { try audit(.modelWeights) }
    @MainActor func testBenchmark() throws { try audit(.benchmark) }
    @MainActor func testPrivacy() throws { try audit(.privacy) }

    /// Not clipping or Dynamic Type: at the standard size the audit only predicts
    /// those, and it is wrong about rows that larger text pushes off the screen.
    /// `LargeTextTests` runs both at the largest size instead.
    private static let types = XCUIAccessibilityAuditType.all.subtracting([.textClipped, .dynamicType])

    @MainActor
    private func audit(_ screen: CairnScreen) throws {
        continueAfterFailure = true
        let app = screen.open()
        try app.audit("audit-\(screen.rawValue)", in: self, for: Self.types)
    }
}

@MainActor
extension XCUIApplication {
    /// Runs the audit and reports each finding with the element it is about.
    func audit(
        _ name: String, in test: XCTestCase, for types: XCUIAccessibilityAuditType = .all,
        ignoringUnnamedClipping: Bool = false
    ) throws {
        keepScreenshot(name, in: test)
        try performAccessibilityAudit(for: types) { issue in
            if Self.isKnownFalseAlarm(issue) { return true }
            if ignoringUnnamedClipping, issue.element == nil, issue.auditType == .textClipped { return true }
            let element = issue.element.map {
                "\($0.elementType.rawValue) '\($0.identifier)' \"\($0.label.prefix(60))\" \($0.frame)"
            } ?? "no element"
            XCTFail("\(name): \(issue.compactDescription) | \(element) | \(issue.detailedDescription)")
            return true
        }
    }

    /// Findings that were checked by hand and are not faults in Cairn.
    private static func isKnownFalseAlarm(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        guard let element = issue.element else { return false }
        switch issue.auditType {
        case .contrast:
            // Measured in the screenshot: 6.1:1. The audit seems to include the
            // button's glass edge.
            return element.identifier == "cancel-recording"
        case .dynamicType:
            // iOS keeps navigation bar buttons one size, and shows a large
            // version while one is held down.
            return element.identifier == "cancel-recording"
        case .textClipped:
            // These wrap under their icon. The screenshots at the largest size
            // show every line whole.
            return ["Record a voice note", "Import audio"].contains(element.label)
                || element.identifier == "transcription-status"
        case .hitRegion:
            // UIKit's own button inside the search field.
            return element.label == "Clear text"
        default:
            return false
        }
    }
}
