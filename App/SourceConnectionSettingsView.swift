import SwiftUI

struct SourceConnectionSettingsView: View {
    let deployment: DeploymentStore
    let connections: SourceConnectionCoordinator
    @State private var cleanupError: String?
    private var references: [SourceAuthorizationReference] {
        Array(Set(deployment.configuration.sources.compactMap(\.authorization) + [deployment.configuration.boardAuthorization].compactMap { $0 }))
            .sorted { $0.origin.absoluteString == $1.origin.absoluteString ? $0.id.uuidString < $1.id.uuidString : $0.origin.absoluteString < $1.origin.absoluteString }
    }
    private var origins: [URL] {
        Array(Set((deployment.configuration.sources.map(\.endpoint) + [deployment.configuration.boardURL].compactMap { $0 })
            .compactMap { try? SourceAuthorizationReference.origin(of: $0) })).sorted { $0.absoluteString < $1.absoluteString }
    }
    /// Visible endpoint context also distinguishes duplicate titles for spoken controls.
    static func endpointContext(_ source: OperationalSource, among candidates: [OperationalSource]) -> String {
        func path(_ value: OperationalSource) -> String { value.endpoint.path.isEmpty ? "/" : value.endpoint.path }
        func context(_ value: OperationalSource) -> String {
            if let binding = value.homepage {
                return binding.group + " / " + binding.service + " · " + String(localized: "Widget \(binding.index + 1)")
            }
            return path(value) == "/" ? "" : path(value)
        }
        var parts = [context(source)].filter { !$0.isEmpty }
        let origin = try? SourceAuthorizationReference.origin(of: source.endpoint)
        let matches = candidates.filter {
            $0.title == source.title && context($0) == context(source)
                && (try? SourceAuthorizationReference.origin(of: $0.endpoint)) == origin
        }
        if matches.count > 1 {
            if source.homepage != nil, path(source) != "/" { parts.append(path(source)) }
            if matches.filter({ path($0) == path(source) }).count > 1 { parts.append(source.id) }
        }
        return parts.joined(separator: " · ")
    }
    var body: some View {
        List {
            Section {
                Text("Credentials belong to a server connection. Choose which endpoints may use them; Beszel sign-in stays separate.")
                Text("HTTP connections are unencrypted. Use HTTPS when available.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Saved connections") {
                if references.isEmpty { Text("Sources currently use anonymous access.") }
                ForEach(references) { reference in
                    NavigationLink {
                        SourceConnectionEditor(deployment: deployment, connections: connections, origin: reference.origin, reference: reference)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(reference.origin.absoluteString)
                            Text(reference.method == .basic ? "HTTP Basic" : "Bearer token").font(.caption).foregroundStyle(.secondary)
                            if deployment.configuration.boardAuthorization == reference {
                                Text("Homepage board").font(.caption)
                            }
                            let assigned = deployment.configuration.sources.filter { $0.authorization == reference }
                            if let first = assigned.first {
                                Text(first.title).font(.caption)
                                let context = Self.endpointContext(first, among: deployment.configuration.sources)
                                if !context.isEmpty { Text(context).font(.caption).foregroundStyle(.secondary) }
                            }
                            if assigned.count > 1 { Text("\(assigned.count - 1) additional endpoints").font(.caption).foregroundStyle(.secondary) }
                        }
                        .accessibilityElement(children: .combine)
                    }.accessibilityIdentifier("source-connection-" + reference.id.uuidString)
                }
            }
            Section("Add credentials") {
                if origins.isEmpty { Text("Save a board endpoint or source first, then add its credentials here.") }
                ForEach(origins, id: \.self) { origin in
                    NavigationLink(origin.absoluteString) {
                        SourceConnectionEditor(deployment: deployment, connections: connections, origin: origin)
                    }.accessibilityIdentifier("source-connection-add")
                }
            }
            if let pending = connections.cleanupReference {
                Section("Credential cleanup") {
                    Text("A secure record still needs removal. Keep this screen open until cleanup succeeds.")
                    Button("Retry credential cleanup") {
                        cleanupError = nil
                        Task {
                            guard !connections.working else { return }
                            let removed = await connections.forget(pending)
                            if !removed { cleanupError = connections.error }
                        }
                    }.disabled(connections.working)
                }
            }
            if let error = cleanupError {
                Section("Connection status") { Text(error).foregroundStyle(.orange).accessibilityIdentifier("source-connection-cleanup-error") }
            }
        }
        .editorTitle(String(localized: "Source credentials"))
    }
}
