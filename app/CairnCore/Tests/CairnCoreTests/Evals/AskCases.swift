@testable import CairnCore

extension AskCase {
    static func make(
        name: String,
        notes: [String],
        question: String,
        expectCited: [String]
    ) -> AskCase {
        AskCase(
            input: .init(name: name, notes: notes, question: question),
            expected: nil,
            expectedCitedTexts: expectCited)
    }

    static let all: [AskCase] = [
        make(
            name: "groceries",
            notes: ["Buy oat milk and bananas", "Interview Sam for iOS"],
            question: "What groceries did I note?",
            expectCited: ["oat milk"]),
        make(
            name: "hiring",
            notes: ["Hiring plan: two engineers", "Dentist appointment Tuesday"],
            question: "What did I write about hiring?",
            expectCited: ["Hiring plan"]),
        make(
            name: "missing",
            notes: ["Weekend hiking ideas"],
            question: "What did I decide about the cloud budget?",
            expectCited: []),
        make(
            name: "budget-worry",
            notes: ["We are overspending on cloud infra every month", "Pasta recipe"],
            question: "Any budget worries?",
            expectCited: ["overspending"]),
        make(
            name: "multi",
            notes: ["Sprint goals for mobile", "Sprint goals for backend platform"],
            question: "Sprint goals",
            expectCited: ["Sprint goals"]),
    ]
}