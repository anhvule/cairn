import CairnCore
import SwiftUI
import WeightsInbox

extension ModelWeightsManager {
    static let live: ModelWeightsManager = {
        #if DEBUG
        if let made = DebugFixtures.modelWeights { return made }
        #endif
        let inbox = WeightsInbox()
        return ModelWeightsManager(transport: BackgroundAssetsTransport(inbox: inbox), inbox: inbox)
    }()
}

/// The open models: what each one takes, and buttons to download, use and
/// delete it.
struct ModelWeightsView: View {
    let manager: ModelWeightsManager
    let use: (ModelWeightsOffering) -> Void
    let delete: (ModelWeightsOffering) -> Void

    var body: some View {
        Section {
            ForEach(manager.offerings) { offering in
                ModelWeightsRow(
                    offering: offering, manager: manager,
                    use: { use(offering) }, delete: { delete(offering) })
            }
        } header: {
            Text("MLX model weights")
                .foregroundStyle(Color.readableSecondary)
        } footer: {
            Text(
                "Cairn downloads a model only when you ask, from huggingface.co, and sends nothing from your notes. It also uses mobile data, so Wi-Fi is better. The download goes on when you leave Cairn, unless Low Power Mode is on or Background App Refresh is off. Open Cairn again afterwards to finish."
            )
            .foregroundStyle(Color.readableSecondary)
        }
    }
}

/// Shown apart from the models, because deleting the one in use leaves MLX.
struct FreedSpaceView: View {
    let bytes: UInt64

    var body: some View {
        Section {
            Text("Deleting the model freed \(ModelWeightsManager.format(bytes)).")
                .font(.footnote)
                .foregroundStyle(Color.readableSecondary)
                .accessibilityIdentifier("weights-freed")
        }
    }
}

private struct ModelWeightsRow: View {
    let offering: ModelWeightsOffering
    let manager: ModelWeightsManager
    let use: () -> Void
    let delete: () -> Void

    @State private var confirmsDeleting = false

    var body: some View {
        // Separate rows, so that each button in the list has its own.
        VStack(alignment: .leading, spacing: 8) {
            Text(offering.displayName)
                .font(.headline)
                .accessibilityIdentifier("weights-row")
            LabeledContent("Download size", value: ModelWeightsManager.format(offering.downloadBytes))
            LabeledContent("Memory in use, up to", value: ModelMemoryPolicy.format(offering.estimatedMemoryBytes))
            if let reason = manager.blockReason(for: offering) {
                note(reason, "weights-blocked")
            }
            if let problem = manager.problem(with: offering) {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(Color.readableError)
                    .accessibilityIdentifier("weights-problem")
            }
            status
        }
        .padding(.vertical, 4)
        actions
    }

    @ViewBuilder private var status: some View {
        switch manager.state(of: offering) {
        case .absent:
            EmptyView()
        case .downloading(let received):
            ProgressView(value: Double(received), total: Double(offering.downloadBytes)) {
                Text("Downloading")
            } currentValueLabel: {
                Text("\(ModelWeightsManager.format(received)) of \(ModelWeightsManager.format(offering.downloadBytes))")
                    .foregroundStyle(Color.readableSecondary)
            }
            .accessibilityIdentifier("weights-progress")
        case .checking:
            HStack {
                ProgressView()
                Text("Checking the files")
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("weights-checking")
        case .installed:
            note(manager.inUse == offering.id ? "Downloaded, in use" : "Downloaded", "weights-installed")
        }
    }

    @ViewBuilder private var actions: some View {
        switch manager.state(of: offering) {
        case .absent:
            if manager.blockReason(for: offering) == nil {
                Button("Download") { manager.download(offering) }
                    .disabled(!manager.canDownload(offering))
                    .accessibilityIdentifier("weights-download-\(offering.id)")
            }
            if manager.problem(with: offering) != nil {
                Button("Discard this download") { Task { await manager.cancel(offering) } }
                    .accessibilityIdentifier("weights-discard-\(offering.id)")
            }
        case .downloading, .checking:
            Button("Cancel download", role: .cancel) { Task { await manager.cancel(offering) } }
                .accessibilityIdentifier("weights-cancel-\(offering.id)")
        case .installed:
            if manager.inUse != offering.id, manager.blockReason(for: offering) == nil {
                Button("Use this model", action: use)
                    .accessibilityIdentifier("weights-use-\(offering.id)")
            }
            Button("Delete model", role: .destructive) { confirmsDeleting = true }
                .foregroundStyle(Color.readableError)
                .accessibilityIdentifier("weights-delete-\(offering.id)")
                .confirmationDialog(
                    "Delete \(offering.displayName)?", isPresented: $confirmsDeleting, titleVisibility: .visible
                ) {
                    Button("Delete", role: .destructive, action: delete)
                } message: {
                    Text(manager.inUse == offering.id
                        ? "Cairn then uses Apple Intelligence. You can download the model again."
                        : "You can download it again.")
                }
        }
    }

    private func note(_ text: String, _ identifier: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Color.readableSecondary)
            .accessibilityIdentifier(identifier)
    }
}
