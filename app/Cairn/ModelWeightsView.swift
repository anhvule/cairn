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
        } footer: {
            Text(
                "Downloading weights is an explicit choice. Cairn fetches only the open model archive, never your notes. Bytes arrive via Background Assets; they are not bundled in the app."
            )
        }
        if let freed = manager.lastFreedBytes {
            Section {
                Text("Deleted weights freed \(formatBytes(freed)).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        if let error = manager.lastError {
            Section {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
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
            LabeledContent("Download size") {
                Text(formatBytes(offering.downloadBytes))
            }
            LabeledContent("Est. memory when loaded") {
                Text(formatBytes(offering.estimatedMemoryBytes))
            }
            if manager.installedIDs.contains(offering.id) {
                Text("Downloaded")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Delete downloaded weights", role: .destructive) {
                    manager.delete(offering)
                }
            } else if let block = manager.blockReason(for: offering) {
                Text(block)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if !offering.hasDownloadSource {
                Text(ModelWeightsOffering.unpublishedArchiveMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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