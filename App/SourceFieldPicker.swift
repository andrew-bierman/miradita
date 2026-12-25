import SwiftUI

/// Embed in the caller's navigation stack. Selection updates a draft; the caller owns save/cancel.
struct SourceFieldPicker: View {
    let catalog: SourceFieldCatalog
    let onSelect: (SourceFieldDescriptor) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let root = catalog.root {
                SourceFieldPickerPage(field: root, title: String(localized: "Available fields"), onSelect: onSelect)
            } else {
                List {
                    Text(catalog.unavailableReason ?? "No source response is available. Refresh the source before choosing a field.")
                    #if os(tvOS)
                    Button("Back") { dismiss() }
                    #endif
                }
                .editorTitle(String(localized: "Available fields"))
            }
        }
        .accessibilityIdentifier("source-field-picker")
    }
}

private struct SourceFieldPickerPage: View {
    let field: SourceFieldDescriptor
    var title: String?
    let onSelect: (SourceFieldDescriptor) -> Void

    var body: some View {
        List {
            Section("Source field") {
                Text(field.name).font(.headline)
                Text("Type: \(field.type.rawValue)")
                if let unit = field.unit { Text("Declared unit: \(unit)") }
                if let path = field.path {
                    Text(path.displayPath).font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let notice = field.selectionNotice {
                    Text(notice).fixedSize(horizontal: false, vertical: true)
                }
            }
            if field.isSelectable {
                Section {
                    Button("Use this field") { onSelect(field) }
                        .accessibilityIdentifier("source-field-select")
                    Text("Selection changes the draft only. Save or cancel in the field editor.").font(.caption)
                }
            }
            if !field.children.isEmpty {
                Section("Fields and items") {
                    ForEach(field.children.indices, id: \.self) { index in
                        let child = field.children[index]
                        NavigationLink {
                            SourceFieldPickerPage(field: child, onSelect: onSelect)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(child.name).lineLimit(2)
                                Text(child.type.rawValue).font(.caption).foregroundStyle(.secondary)
                                if child.path == nil { Text("Ambiguous location").font(.caption) }
                            }
                        }.accessibilityIdentifier("source-field-item-\(index)")
                    }
                }
            } else if field.availability == .container {
                Text("This container is empty in the current response.")
            }
        }
        .editorTitle(title ?? field.name)
    }
}
