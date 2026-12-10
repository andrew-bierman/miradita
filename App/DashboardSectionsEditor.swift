import SwiftUI

struct DashboardSectionsEditor: View {
    let configuration: DashboardConfiguration
    let add: (String, String) -> Bool
    let rename: (String, String) -> Bool
    let move: (String, Int) -> Bool
    let remove: (String, String?) -> Bool
    @State private var selectedID: String?
    @State private var adding = false

    var body: some View {
        List {
            Section {
                Text("Group cards without changing their sources. Section changes stay in the layout draft until Done.")
                    .foregroundStyle(.secondary)
                Button("Add section") { adding = true }.accessibilityIdentifier("sections-add")
            }
            if configuration.sections?.isEmpty != false {
                Text("Cards are ungrouped. The first section will contain the existing cards.")
            }
            ForEach(configuration.sections ?? []) { section in
                Button { selectedID = section.id } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(configuration.sectionChoiceLabel(section))
                        Text("^[\(section.cardIDs.count) card](inflect: true)").foregroundStyle(.secondary)
                    }
                }.accessibilityIdentifier("section-open-" + section.id)
            }
        }
        .editorTitle(String(localized: "Sections"))
        .navigationDestination(item: $selectedID) { id in
            if let section = configuration.sections?.first(where: { $0.id == id }) {
                DashboardSectionEditor(existing: section, configuration: configuration,
                    save: { rename(id, $0) }, move: { move(id, $0) }, remove: { remove(id, $0) })
            }
        }
        .navigationDestination(isPresented: $adding) {
            DashboardSectionEditor(existing: nil, configuration: configuration,
                save: { add(UUID().uuidString, $0) }, move: { _ in false }, remove: { _ in false })
        }
    }
}
