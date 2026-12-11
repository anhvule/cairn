import CairnCore
import Foundation
import Testing

/// Availability, exercised through CairnCore's public API with the scripted fake.
@MainActor
@Suite("Model availability")
struct AvailabilityTests {
    nonisolated static let unavailableStates = ModelAvailability.allCases.filter { $0 != .available }

    @Test("Capture and the note list work in every availability state",
          arguments: ModelAvailability.allCases)
    func captureAlwaysWorks(state: ModelAvailability) throws {
        let engine = try CairnEngine(
            storage: .inMemory,
            model: ScriptedModel(.text(["unused"])),
            availability: { state },
            contextBudget: .words(4096)
        )

        let note = try engine.capture(text: "Buy milk")

        #expect(engine.availability == state)
        #expect(engine.notes == [note])
    }

    @Test("A summary is refused with the reason while AI features are off",
          arguments: unavailableStates)
    func summaryRefused(state: ModelAvailability) async throws {
        let engine = try CairnEngine(
            storage: .inMemory,
            model: ScriptedModel(.text(["must not be generated"])),
            availability: { state },
            contextBudget: .words(4096)
        )
        let note = try engine.capture(text: "Buy milk")

        await #expect(throws: SummaryError.unavailable(state)) {
            for try await _ in engine.summary(of: note) {}
        }
    }

    @Test("Every unavailable state explains itself differently")
    func distinctNotices() throws {
        #expect(ModelAvailability.available.notice == nil)

        let notices = try Self.unavailableStates.map { try #require($0.notice) }

        #expect(Set(notices.map(\.title)).count == notices.count)
        #expect(Set(notices.map(\.message)).count == notices.count)
    }

    @Test("Only a model that is still downloading is shown as in progress")
    func downloadingIsInProgress() {
        let inProgress = ModelAvailability.allCases.filter { $0.notice?.isInProgress == true }

        #expect(inProgress == [.modelNotReady])
    }

    @Test("AI features turn on by themselves when the model becomes available",
          .timeLimit(.minutes(1)))
    func turnsOnWithoutRelaunch() async throws {
        let model = SwitchableAvailability(.modelNotReady)
        let engine = try CairnEngine(
            storage: .inMemory,
            model: ScriptedModel(.text(["A summary."])),
            availability: { model.value },
            contextBudget: .words(4096)
        )
        let note = try engine.capture(text: "Buy milk")
        let monitor = Task { await engine.monitorAvailability(every: .milliseconds(5)) }
        defer { monitor.cancel() }
        #expect(engine.availability == .modelNotReady)

        model.value = .available
        while engine.availability != .available {
            try await Task.sleep(for: .milliseconds(5))
        }

        var summary = ""
        for try await soFar in engine.summary(of: note) { summary = soFar }
        #expect(summary == "A summary.")
    }

    @Test("A change in availability is observable, so views update")
    func changeIsObserved() async throws {
        let model = SwitchableAvailability(.appleIntelligenceOff)
        let engine = try CairnEngine(
            storage: .inMemory,
            model: ScriptedModel(.text([])),
            availability: { model.value },
            contextBudget: .words(4096)
        )

        await confirmation { changed in
            withObservationTracking {
                _ = engine.availability
            } onChange: {
                changed()
            }
            model.value = .available
            engine.refreshAvailability()
        }

        #expect(engine.availability == .available)
    }
}

/// Stands in for the system model's availability, which a test can change.
@MainActor
final class SwitchableAvailability {
    var value: ModelAvailability

    init(_ value: ModelAvailability) {
        self.value = value
    }
}
