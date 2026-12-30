import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// iCloud sync status and controls, the opt-in iCloud Keychain toggle, and version history.
struct SyncHistorySettingsView: View {
    let sync: DashboardSyncEngine

    @Environment(\.capabilityPolicy) private var policy
    @Environment(\.dismiss) private var dismiss
    @Environment(\.settingsDetailDismiss) private var settingsDetailDismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(DashboardSyncPolicy.keychainSyncPreferenceKey) private var keychainSyncEnabled = false
    @State private var pendingRestore: ICloudSyncEnvelope?
    @State private var pendingChoice: DashboardSyncChoice?
    @State private var confirmRemoval = false

    private func closeView() {
        if let settingsDetailDismiss { settingsDetailDismiss() }
        else { dismiss() }
    }

    var body: some View {
        List {
            if policy.allows(.iCloudSync), sync.status != .unavailable {
                messages
                if case .paused(let pause) = sync.status { choices(for: pause) }
                syncSection
                keychainSection
                historySection
            } else {
                Section("iCloud Sync") {
                    Text("iCloud sync is not available in this build. Dashboards and sources are saved on this device.")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("sync-history-unavailable")
                }
            }
            #if os(tvOS)
            Section {
                Button("Close") { closeView() }
                    .accessibilityIdentifier("sync-history-close")
            }
            #endif
        }
        #if os(tvOS)
        .frame(maxWidth: 1200)
        .frame(maxWidth: .infinity)
        #endif
        .foregroundStyle(.primary)
        .editorTitle("Version History & Sync")
        #if !os(tvOS)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { closeView() } label: { EditorBarLabel("Close", systemImage: "xmark") }
                    .accessibilityIdentifier("sync-history-close")
                    #if os(macOS)
                    .keyboardShortcut(.cancelAction)
                    #endif
            }
        }
        #endif
        .alert("Restore this version?", isPresented: isPresented($pendingRestore), presenting: pendingRestore) { snapshot in
            Button("Restore", role: .destructive) { sync.restore(snapshotID: snapshot.id) }
            Button("Cancel", role: .cancel) { }
        } message: { snapshot in
            Text("Replace the dashboards and sources on this device with “\(snapshot.dashboard.title)” from \(snapshot.deviceName)? Your current configuration will be saved in Version History. While sync is on, your other devices receive the restored version too.")
        }
        .alert("Replace dashboards?", isPresented: isPresented($pendingChoice), presenting: pendingChoice) { choice in
            Button("Replace", role: .destructive) { sync.resolve(choice) }
            Button("Cancel", role: .cancel) { }
        } message: { choice in
            Text(choice == .useICloud
                ? "The dashboards and sources on this device are replaced by the iCloud version. A backup stays on this device."
                : "The iCloud version is replaced by the dashboards and sources on this device, for every device using this account. The replaced version is saved in Version History.")
        }
        .alert("Remove dashboards from iCloud?", isPresented: $confirmRemoval) {
            Button("Remove from iCloud", role: .destructive) { sync.removeICloudData() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This deletes the synced copy and its version history and turns sync off here. Dashboards already on your devices stay there.")
        }
    }

    @ViewBuilder private var messages: some View {
        if let error = sync.actionError {
            Section {
                Text(error)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("sync-history-error")
            }
        }
        if let notice = sync.notice {
            Section {
                Text(notice)
                    .accessibilityIdentifier("sync-history-notice")
                Button("Dismiss") { sync.dismissNotice() }
                    .accessibilityIdentifier("sync-history-notice-dismiss")
            }
        }
    }

    private func choices(for pause: DashboardSyncPause) -> some View {
        Section("Choose which dashboards to keep") {
            Text(explanation(of: pause))
                .accessibilityIdentifier("sync-history-paused")
            if sync.hasICloudData {
                if pause != .cannotCombine {
                    Button("Combine both") { sync.resolve(.combine) }
                        .accessibilityIdentifier("sync-history-combine")
                }
                Button("Use the iCloud version") { pendingChoice = .useICloud }
                    .accessibilityIdentifier("sync-history-use-icloud")
                Button("Use this device’s version") { pendingChoice = .useThisDevice }
                    .accessibilityIdentifier("sync-history-use-device")
            } else {
                Button("Upload this device’s dashboards") { sync.resolve(.useThisDevice) }
                    .accessibilityIdentifier("sync-history-upload")
            }
        }
    }

    private var syncSection: some View {
        Section {
            Toggle("Sync dashboards with iCloud", isOn: Binding(get: { sync.isEnabled }, set: { sync.setEnabled($0) }))
                .accessibilityIdentifier("sync-history-enabled")
            LabeledContent("Status", value: statusTitle)
                .accessibilityIdentifier("sync-history-status")
            if case .failed(let reason) = sync.status {
                Text(reason)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("sync-history-failure")
            }
            if sync.isEnabled {
                if let date = sync.lastSyncedAt {
                    LabeledContent("Last synced", value: date.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Revision", value: "\(sync.revision)")
                }
                if let wasLocal = sync.lastChangeWasLocal {
                    LabeledContent("Last change from", value: wasLocal ? String(localized: "This device") : String(localized: "Another device"))
                }
                VStack(alignment: .leading, spacing: 6) {
                    LabeledContent(
                        "iCloud storage",
                        value: "\(ByteCountFormatter.string(fromByteCount: Int64(sync.byteUsage), countStyle: .file)) / 1 MB"
                    )
                    MetricUtilizationBar(
                        percent: min(100, max(0, Double(sync.byteUsage) / 10_485.76)),
                        height: 5
                    )
                    .equatable()
                }
                Button("Sync now", systemImage: "arrow.triangle.2.circlepath.icloud") { sync.refresh() }
                    .accessibilityIdentifier("sync-history-sync-now")
                Button("Remove from iCloud", role: .destructive) { confirmRemoval = true }
                    .accessibilityIdentifier("sync-history-remove")
            }
        } header: {
            Text("iCloud Sync")
        } footer: {
            Text("Shares layouts, cards and sources, including private server addresses, through your iCloud account. The selected layout, columns, density and TV paging stay separate on each device. Passwords, tokens and live data are never included. iCloud delivers changes when it can, so other devices may update later.")
        }
    }

    private var keychainSection: some View {
        Section {
            Toggle("Sync credentials via iCloud Keychain", isOn: $keychainSyncEnabled)
                .accessibilityIdentifier("sync-history-keychain-toggle")
            Text("When enabled, Beszel sign-in tokens and source credentials use end-to-end encrypted iCloud Keychain, separate from dashboard sync. Credentials never touch iCloud Key-Value Storage. Changes take effect after restarting Miradita.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text("iCloud Keychain")
        }
    }

    private var historySection: some View {
        Section {
            if sync.history.isEmpty {
                Text("Versions appear here when sync or a restore replaces your dashboards.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                let rowLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
                ForEach(sync.history) { snapshot in
                    rowLayout {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(snapshot.dashboard.title)
                                .font(.headline)
                            Text(detail(of: snapshot))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(snapshot.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !dynamicTypeSize.isAccessibilitySize {
                            Spacer()
                        }
                        Button("Restore") { pendingRestore = snapshot }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("sync-history-restore-\(snapshot.id.uuidString)")
                    }
                    .padding(.vertical, 4)
                }
            }
            if sync.hasDeviceBackup {
                Button("Delete the backup on this device", role: .destructive) { sync.deleteDeviceBackup() }
                    .accessibilityIdentifier("sync-history-delete-backup")
            }
        } header: {
            Text("Version History")
        } footer: {
            Text("Keeps up to \(ICloudSyncHistoryStore.defaultMaxHistoryCount) versions within the 1 MB iCloud limit. Older versions are removed first.")
        }
    }

    private var statusTitle: String {
        switch sync.status {
        case .unavailable: String(localized: "Unavailable in this build")
        case .off: String(localized: "Off")
        case .current: String(localized: "On")
        case .paused: String(localized: "Paused")
        case .failed: String(localized: "Needs attention")
        }
    }

    private func explanation(of pause: DashboardSyncPause) -> String {
        switch pause {
        case .accountChanged:
            String(localized: "iCloud contains dashboards this device was not syncing with, usually because the iCloud account changed. Nothing has been changed on this device or in iCloud.")
        case .cloudDataMissing:
            String(localized: "The synced dashboards are no longer in iCloud. You may be signed out or using another account, or they were removed from another device. Your dashboards are still on this device.")
        case .cannotCombine:
            String(localized: "The dashboards on this device and in iCloud cannot be merged automatically. Together they exceed a limit, or there is no room to back up a replaced version. Nothing has been changed.")
        }
    }

    private func detail(of snapshot: ICloudSyncEnvelope) -> String {
        let revision = "v\(snapshot.revision) • \(snapshot.deviceName)"
        guard let layouts = snapshot.layouts, layouts.count > 1 else { return revision }
        return revision + " • " + layouts.map(\.name).joined(separator: ", ")
    }

    private func isPresented<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }

    static var currentDeviceName: String {
        #if os(macOS)
        return Host.current().localizedName ?? "Mac"
        #elseif os(iOS) || os(tvOS)
        return UIDevice.current.name
        #else
        return ProcessInfo.processInfo.hostName
        #endif
    }
}
