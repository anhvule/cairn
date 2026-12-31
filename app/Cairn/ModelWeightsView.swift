import CairnCore
import SwiftUI

struct ModelWeightsView: View {
    @Bindable var manager: ModelWeightsManager

    var body: some View {
        Section {
            ForEach(manager.offerings) { offering in
                ModelWeightsRow(offering: offering, manager: manager)
            }
        } header: {
            Text("MLX model weights")
                .foregroundStyle(Color.readableSecondary)
        } footer: {
            Text(
                "Downloading weights is an explicit choice. Cairn fetches only the open model archive, never your notes. Bytes arrive via Background Assets; they are not bundled in the app."
            )
            .foregroundStyle(Color.readableSecondary)
        }
        if let freed = manager.lastFreedBytes {
            Section {
                Text("Deleted weights freed \(formatBytes(freed)).")
                    .font(.footnote)
                    .foregroundStyle(Color.readableSecondary)
            }
        }
        if let error = manager.lastError {
            Section {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(Color.readableError)
            }
        }
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

private struct ModelWeightsRow: View {
    let offering: ModelWeightsOffering
    @Bindable var manager: ModelWeightsManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(offering.displayName)
                .font(.headline)
                .accessibilityIdentifier("weights-row")
            LabeledContent("Download size") {
                Text(formatBytes(offering.downloadBytes))
            }
            LabeledContent("Est. memory when loaded") {
                Text(formatBytes(offering.estimatedMemoryBytes))
            }
            if manager.installedIDs.contains(offering.id) {
                Text("Downloaded")
                    .font(.subheadline)
                    .foregroundStyle(Color.readableSecondary)
                Button("Delete downloaded weights", role: .destructive) {
                    manager.delete(offering)
                }
            } else if let block = manager.blockReason(for: offering) {
                Text(block)
                    .font(.footnote)
                    .foregroundStyle(Color.readableSecondary)
            } else if !offering.hasDownloadSource {
                Text(ModelWeightsOffering.unpublishedArchiveMessage)
                    .font(.footnote)
                    .foregroundStyle(Color.readableSecondary)
            } else if manager.activeDownloadID == offering.id {
                ProgressView(value: manager.downloadProgress) {
                    Text("Downloading…")
                }
            } else {
                Button("Download") {
                    Task { await manager.download(offering) }
                }
                .disabled(!manager.canDownload(offering))
            }
        }
        .padding(.vertical, 4)
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}