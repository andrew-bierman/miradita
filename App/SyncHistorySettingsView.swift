import DashboardCore
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Displays iCloud KVS sync status, opt-in iCloud Keychain toggle, and Version History -> Restore.
struct SyncHistorySettingsView: View {
    let configuration: ConfigurationStore
    let deployment: DeploymentStore
    private let historyStore = ICloudSyncHistoryStore()

    @AppStorage("miradita.icloud.keychain.sync.v1") private var keychainSyncEnabled = false
    @State private var currentEnvelope: ICloudSyncEnvelope?
    @State private var history: [ICloudSyncEnvelope] = []
    @State private var byteUsage = 0
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var pendingRestore: ICloudSyncEnvelope?

    var body: some View {
        List {
            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("sync-history-error")
                }
            }

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("sync-history-status")
                }
            }

            Section("iCloud Sync") {
                if let currentEnvelope {
                    LabeledContent("Active revision", value: "v\(currentEnvelope.revision)")
                    LabeledContent("Last updated", value: currentEnvelope.updatedAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Device", value: currentEnvelope.deviceName)
                } else {
                    Text("No iCloud snapshot synced yet.")
                        .foregroundStyle(.secondary)
                }

                LabeledContent(
                    "KVS usage",
                    value: "\(ByteCountFormatter.string(fromByteCount: Int64(byteUsage), countStyle: .file)) / 1 MB"
                )

                Button("Sync now", systemImage: "icloud.and.arrow.up.fill") {
                    syncNow()
                }
                .accessibilityIdentifier("sync-history-sync-now")
            }

            Section {
                Toggle("Sync credentials via iCloud Keychain", isOn: $keychainSyncEnabled)
                    .accessibilityIdentifier("sync-history-keychain-toggle")
                Text("When enabled, Beszel sign-in tokens and source credentials use end-to-end encrypted iCloud Keychain (`kSecAttrSynchronizable`). Credentials never touch iCloud Key-Value Storage.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("iCloud Keychain")
            }

            Section {
                if history.isEmpty {
                    Text("Previous versions appear here automatically whenever a newer configuration is synced or restored.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(history) { snapshot in
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(snapshot.dashboard.title)
                                    .font(.headline)
                                Text("v\(snapshot.revision) • \(snapshot.deviceName)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Text(snapshot.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Restore") {
                                pendingRestore = snapshot
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("sync-history-restore-\(snapshot.id.uuidString)")
                        }
                        .padding(.vertical, 4)
                    }
                }
            } header: {
                Text("Version History → Restore")
            } footer: {
                Text("Keeps a rolling buffer of up to \(ICloudSyncHistoryStore.defaultMaxHistoryCount) snapshots within the 1 MB iCloud KVS budget.")
            }
        }
        .editorTitle("Version History & Sync")
        .onAppear(perform: reload)
        .alert("Restore this version?", isPresented: Binding(
            get: { pendingRestore != nil },
            set: { if !$0 { pendingRestore = nil } }
        )) {
            if let snapshot = pendingRestore {
                Button("Restore v\(snapshot.revision)", role: .destructive) {
                    restore(snapshot)
                }
            }
            Button("Cancel", role: .cancel) {
                pendingRestore = nil
            }
        } message: {
            if let snapshot = pendingRestore {
                Text("Replace the current dashboard and sources with “\(snapshot.dashboard.title)” from \(snapshot.deviceName)? Your current configuration will be saved in Version History.")
            }
        }
    }

    private func reload() {
        do {
            currentEnvelope = try historyStore.loadCurrent()
            history = try historyStore.loadHistory()
            byteUsage = historyStore.estimatedByteUsage()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func syncNow() {
        do {
            let nextRevision = (currentEnvelope?.revision ?? 0) + 1
            let candidate = ICloudSyncEnvelope(
                revision: nextRevision,
                updatedAt: .now,
                deviceName: currentDeviceName,
                dashboard: configuration.configuration,
                deployment: deployment.configuration
            )
            let resolution = try historyStore.push(candidate)
            applyResolution(resolution)
            statusMessage = resolution.acceptedCandidate
                ? "Synced v\(resolution.active.revision) to iCloud."
                : "Pulled newer v\(resolution.active.revision) from \(resolution.active.deviceName)."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func restore(_ snapshot: ICloudSyncEnvelope) {
        pendingRestore = nil
        do {
            let resolution = try historyStore.restore(
                snapshotID: snapshot.id,
                deviceName: currentDeviceName
            )
            applyResolution(resolution)
            statusMessage = "Restored “\(snapshot.dashboard.title)” as v\(resolution.active.revision)."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applyResolution(_ resolution: ICloudSyncResolution) {
        do {
            let dashboardData = try resolution.active.dashboard.encoded()
            let deploymentData = try resolution.active.deployment.encoded()
            _ = configuration.apply(dashboardData)
            _ = deployment.apply(deploymentData)
            currentEnvelope = resolution.active
            history = resolution.history
            byteUsage = historyStore.estimatedByteUsage()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var currentDeviceName: String {
        #if os(macOS)
        return Host.current().localizedName ?? "Mac"
        #elseif os(iOS) || os(tvOS)
        return UIDevice.current.name
        #else
        return ProcessInfo.processInfo.hostName
        #endif
    }
}
