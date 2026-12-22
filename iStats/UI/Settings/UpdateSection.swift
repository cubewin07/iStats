import SwiftUI
import AppKit
import iStatsCore

/// Update state with the one button that moves it forward.
struct UpdateRow: View {
    @ObservedObject var updateManager: UpdateManager
    @State private var releaseNotesUpdate: AvailableUpdate?

    var body: some View {
        content
            .sheet(item: Binding(
                get: { releaseNotesUpdate.map(IdentifiableUpdate.init) },
                set: { if $0 == nil { releaseNotesUpdate = nil } }
            )) { item in
                ReleaseNotesSheet(update: item.update)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch updateManager.state {
        case .idle:
            LabeledContent("Software Update") {
                Button("Check for Updates…") {
                    Task { await updateManager.checkForUpdates(isAutomatic: false) }
                }
            }

        case .checking:
            LabeledContent("Software Update") {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Checking for updates…")
                        .foregroundStyle(.secondary)
                }
            }

        case .upToDate(let checkedAt):
            LabeledContent {
                Button("Check for Updates…") {
                    Task { await updateManager.checkForUpdates(isAutomatic: false) }
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("iStats is up to date")
                    Text("Last checked \(checkedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

        case .available(let update):
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Version \(update.version.description) is available")
                            .fontWeight(.medium)
                        if let publishedAt = update.publishedAt {
                            Text("Released \(publishedAt)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Download Update") {
                        Task { await updateManager.downloadAndStage(update) }
                    }
                    .buttonStyle(.borderedProminent)
                }

                HStack(spacing: 12) {
                    Button("Release Notes…") {
                        releaseNotesUpdate = update
                    }
                    .buttonStyle(.link)

                    Button("Skip This Version") {
                        updateManager.skipVersion(update.version)
                    }
                    .buttonStyle(.link)
                }
            }

        case .downloading(let progress):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Downloading update…")
                    Spacer()
                    Text("\(Int((progress * 100).rounded()))%")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                ProgressView(value: progress, total: 1.0)
            }

        case .verifying:
            LabeledContent("Software Update") {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Verifying archive and signature…")
                        .foregroundStyle(.secondary)
                }
            }

        case .readyToInstall(let update, _):
            LabeledContent {
                Button("Install & Relaunch") {
                    Task { await updateManager.installStagedUpdate() }
                }
                .buttonStyle(.borderedProminent)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Version \(update.version.description) is ready to install")
                    Text("iStats will quit briefly and relaunch automatically.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

        case .needsManualInstall(let stagedAppURL):
            LabeledContent {
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([stagedAppURL])
                }
                .buttonStyle(.borderedProminent)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Manual installation required")
                    Text("The current app folder requires administrator permission. Drag the updated app to Applications.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

        case .failed(let message):
            LabeledContent {
                Button("Try Again") {
                    Task { await updateManager.checkForUpdates(isAutomatic: false) }
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Update check failed")
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
    }
}

private struct IdentifiableUpdate: Identifiable {
    let update: AvailableUpdate
    var id: String { update.tagName }
}

private struct ReleaseNotesSheet: View {
    let update: AvailableUpdate
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(update.releaseName)
                        .font(.title3.weight(.semibold))
                    Text("Version \(update.version.description)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Link("View on GitHub", destination: update.releaseURL)
            }

            Divider()

            ScrollView {
                Text(update.releaseNotes.isEmpty ? "No release notes provided." : update.releaseNotes)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }

            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 460, height: 340)
    }
}
