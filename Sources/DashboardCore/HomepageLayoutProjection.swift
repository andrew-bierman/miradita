import Foundation

/// Bounded native labels plus the original group's location in import evidence.
/// The positional path belongs to that import snapshot, not to a future response.
enum HomepageLayoutProjection {
    struct Group: Equatable, Sendable {
        let title: String
        let sourcePath: SourceFieldPath
        let titleNotice: String?
    }

    static func group(names: [String], indices: [Int]) throws -> Group {
        guard !names.isEmpty, names.count == indices.count, names.count <= 9,
              let leaf = names.last, !leaf.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              leaf.count <= 120 else {
            throw ConfigurationError.invalid
        }
        var components: [SourceFieldPath.Component] = []
        for (depth, index) in indices.enumerated() {
            if depth > 0 { components.append(.key("groups")) }
            components.append(.index(index))
        }
        let path = try SourceFieldPath(components: components)
        let breadcrumb = names.joined(separator: " / ")
        if breadcrumb.count <= 120 && names.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 120 }) {
            return Group(title: breadcrumb, sourcePath: path, titleNotice: nil)
        }
        return Group(title: leaf, sourcePath: path,
                     titleNotice: "Full group ancestry cannot form a native section title; the leaf name is displayed. The typed source location retains the original group ancestry for import inspection.")
    }
}
