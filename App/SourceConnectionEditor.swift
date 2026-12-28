import SwiftUI

struct SourceConnectionEditor: View {
    let deployment: DeploymentStore
    let connections: SourceConnectionCoordinator
    let origin: URL
    let reference: SourceAuthorizationReference?
    @Environment(\.dismiss) private var dismiss
    private enum Field: Hashable {
        case username, secret
    }
    @FocusState private var focusedField: Field?
    @State private var method: SourceAuthorizationReference.Method
    @State private var username = ""
    @State private var secret = ""
    @State private var remember = true
    @State private var board: Bool
    @State private var selected: Set<String>
    @State private var expectedGeneration: Int
    @State private var status = ""
    @State private var localError: String?
    @State private var hasSaved = false
    init(deployment: DeploymentStore, connections: SourceConnectionCoordinator, origin: URL, reference: SourceAuthorizationReference? = nil) {
        self.deployment = deployment; self.connections = connections; self.origin = origin; self.reference = reference
        _method = State(initialValue: reference?.method ?? .basic)
        _board = State(initialValue: reference != nil && deployment.configuration.boardAuthorization == reference)
        _selected = State(initialValue: Set(deployment.configuration.sources.filter { reference != nil && $0.authorization == reference }.map(\.id)))
        _expectedGeneration = State(initialValue: deployment.generation)
    }
    private var targets: [OperationalSource] { deployment.configuration.sources.filter { (try? SourceAuthorizationReference.origin(of: $0.endpoint)) == origin } }
    private var boardMatches: Bool { deployment.configuration.boardURL.flatMap { try? SourceAuthorizationReference.origin(of: $0) } == origin }
    var body: some View {
        Form {
            #if !os(tvOS)
            errorSection
            #endif
            Section("Server") {
                Text(origin.absoluteString)
                if origin.scheme == "http" { Text("This connection sends credentials over unencrypted HTTP.").foregroundStyle(.secondary) }
                if !status.isEmpty { Text(status).accessibilityIdentifier("source-connection-status") }
            }
            Section(reference == nil ? "Credentials" : "Replace saved credentials") {
                if reference == nil {
                    Picker("Authentication", selection: $method) {
                        Text("HTTP Basic").tag(SourceAuthorizationReference.Method.basic)
                        Text("Bearer token").tag(SourceAuthorizationReference.Method.bearer)
                    }.accessibilityIdentifier("source-auth-method")
                }
                if method == .basic {
                    TextField("Username", text: $username).autocorrectionDisabled()
                        .focused($focusedField, equals: .username)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .secret }
                        .accessibilityIdentifier("source-auth-username")
                        #if !os(macOS)
                        .textInputAutocapitalization(.never)
                        #endif
                }
                SecureField(method == .basic ? "Password" : "Bearer token", text: $secret)
                    .focused($focusedField, equals: .secret)
                    .submitLabel(.done)
                    .onSubmit {
                        if let reference {
                            if !secret.isEmpty && !connections.working {
                                Task { await saveCredential(reference) }
                            }
                        } else if canCreate {
                            Task { await create() }
                        }
                    }
                    .accessibilityIdentifier("source-auth-secret")
                Toggle("Remember on this device", isOn: $remember).accessibilityIdentifier("source-auth-remember")
                Text("Remember saves these source credentials in this device’s non-syncing Keychain. Saved secrets are never shown here.").font(.caption).foregroundStyle(.secondary)
                if let reference {
                    Button("Save Remember preference") {
                        localError = nil
                        Task {
                            guard !connections.working else { return }
                            if await connections.setRemember(remember, for: reference) { hasSaved = true; status = remember ? "Remembered on this device" : "Available for this app session" }
                            else { localError = connections.error }
                        }
                    }.accessibilityIdentifier("source-auth-save-remember").disabled(connections.working)
                    Button("Save replacement credentials") { Task { await saveCredential(reference) } }
                        .accessibilityIdentifier("source-auth-save-credential").disabled(secret.isEmpty || connections.working)
                }
            }
            Section("Use for these endpoints") {
                if boardMatches { Toggle("Homepage board", isOn: $board).accessibilityIdentifier("source-auth-board") }
                ForEach(targets) { source in
                    let context = SourceConnectionSettingsView.endpointContext(source, among: targets)
                    Toggle(isOn: Binding(get: { selected.contains(source.id) }, set: { if $0 { selected.insert(source.id) } else { selected.remove(source.id) } })) {
                        VStack(alignment: .leading) {
                            Text(source.title)
                            if !context.isEmpty { Text(context).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                        .accessibilityLabel(Text(source.title + (context.isEmpty ? "" : ", " + context)))
                        .accessibilityIdentifier("source-auth-target-" + source.id)
                }
                if let reference {
                    Button("Save endpoint assignments") {
                        localError = nil
                        Task {
                            guard !connections.working else { return }
                            if await connections.assign(reference, deployment: deployment, board: board, sourceIDs: selected, expectedGeneration: expectedGeneration) {
                                expectedGeneration = deployment.generation; hasSaved = true; status = "Endpoint assignments saved."
                            } else { localError = connections.error }
                        }
                    }.accessibilityIdentifier("source-auth-save-assignments").disabled(connections.working)
                } else {
                    #if os(tvOS)
                    Button("Save connection") { Task { await create() } }
                        .accessibilityIdentifier("source-auth-create").disabled(!canCreate)
                    #endif
                }
            }
            if let reference {
                Section {
                    Button("Forget source credentials", role: .destructive) {
                        localError = nil
                        Task {
                            guard !connections.working else { return }
                            if await connections.forget(reference) { hasSaved = true; status = "Credentials forgotten. This connection needs credentials before it can load data."; secret = ""; username = "" }
                            else { localError = connections.error }
                        }
                    }.accessibilityIdentifier("source-auth-forget").disabled(connections.working)
                    Button("Use without authentication") {
                        localError = nil
                        Task {
                            guard !connections.working else { return }
                            if await connections.useAnonymous(reference, deployment: deployment, expectedGeneration: expectedGeneration) { dismiss() }
                            else { localError = connections.error }
                        }
                    }.accessibilityIdentifier("source-auth-anonymous").disabled(connections.working)
                }
            }
            #if os(tvOS)
            errorSection
            Section { closeButton }
            #endif
        }
        .formStyle(.grouped)
        .editorTitle(String(localized: "Source connection"))
        #if !os(tvOS)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { closeButton }
            if reference == nil {
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await create() } } label: {
                        EditorBarLabel("Save", systemImage: "checkmark")
                    }
                        .accessibilityLabel("Save connection")
                        .accessibilityIdentifier("source-auth-create").disabled(!canCreate)
                }
            }
        }
        #endif
        .task {
            if let reference {
                do {
                    let state = try await connections.state(reference)
                    remember = state == .remembered
                    status = state == .missing ? "Credentials needed" : state == .remembered ? "Remembered on this device" : "Available for this app session"
                } catch { localError = error.localizedDescription }
            }
        }
    }
    private var canCreate: Bool { !secret.isEmpty && (board || !selected.isEmpty) && !connections.working }
    @ViewBuilder private var errorSection: some View {
        if let error = localError { Section("Not saved") { Text(error).foregroundStyle(.orange).accessibilityIdentifier("source-auth-error") } }
    }
    private var closeButton: some View {
        Button { secret = ""; username = ""; dismiss() } label: {
            if hasSaved {
                EditorBarLabel("Done", systemImage: "checkmark")
            } else {
                EditorBarLabel("Cancel", systemImage: "xmark")
            }
        }
            .accessibilityIdentifier("source-auth-cancel").disabled(connections.working)
    }
    private func credential() throws -> SourceCredential { try SourceCredential(method: method, username: username, secret: secret) }
    private func create() async {
        localError = nil
        guard !connections.working else { return }
        do {
            if await connections.create(try credential(), origin: origin, remember: remember, deployment: deployment, board: board, sourceIDs: selected, expectedGeneration: expectedGeneration) != nil {
                secret = ""; username = ""; dismiss()
            } else { localError = connections.error }
        } catch { localError = error.localizedDescription }
    }
    private func saveCredential(_ reference: SourceAuthorizationReference) async {
        localError = nil
        guard !connections.working else { return }
        do {
            if await connections.save(try credential(), for: reference, remember: remember) { hasSaved = true; secret = ""; username = ""; localError = nil; status = "Credentials saved." }
            else { localError = connections.error }
        } catch { localError = error.localizedDescription }
    }
}
