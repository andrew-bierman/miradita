/// Immutable preview target. Admission is pure; the owning store still performs its final
/// collection conflict check and whole-collection budget validation before writing.
public struct DashboardImportConfirmation: Sendable {
    public let layoutID: String
    public let original: DashboardOwnedLayout
    public let sourceGeneration: UInt64
    public let authorizationRevision: Int
    public init(layoutID: String, original: DashboardOwnedLayout, sourceGeneration: UInt64, authorizationRevision: Int = 0) {
        self.layoutID = layoutID; self.original = original; self.sourceGeneration = sourceGeneration
        self.authorizationRevision = authorizationRevision
    }
    public func confirm(candidate: DashboardOwnedLayout, currentLayoutID: String, current: DashboardOwnedLayout,
                        sourceGeneration: UInt64, authorizationRevision: Int = 0) throws -> DashboardOwnedLayout {
        guard !layoutID.isEmpty, layoutID == currentLayoutID, original == current, self.sourceGeneration == sourceGeneration, self.authorizationRevision == authorizationRevision
        else { throw DashboardOwnershipError.stalePreview }
        return try candidate.validated()
    }
}


extension DashboardOwnedLayout {
    /// Cross-object references are validated together, not merely each JSON envelope alone.
    @discardableResult public func validated() throws -> Self {
        _ = try configuration.validated(); _ = try ownership.validated()
        let cards = Set(configuration.cards.map(\.id))
        let sections = Set(configuration.sections?.map(\.id) ?? [])
        guard Set(ownership.cardMappings.values).isSubset(of: cards),
              Set(ownership.missingSourceCards.keys).isSubset(of: cards),
              Set(ownership.sectionMappings.values).isSubset(of: sections),
              Set(ownership.overrides.cards.keys).isSubset(of: cards),
              Set(ownership.overrides.sectionTitles.keys).isSubset(of: sections),
              Set(ownership.overrides.sectionOrder ?? []).isSubset(of: sections) else { throw DashboardOwnershipError.invalid }
        return self
    }
}
