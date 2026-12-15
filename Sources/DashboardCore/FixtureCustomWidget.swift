import Foundation

/// Isolated preview only. This is not a portable board schema or provider configuration.
public struct FixtureCustomWidget: Sendable {
    public enum Field: String, Decodable, Sendable { case pending, claimed }
    public enum Layout: String, Decodable, Sendable { case stacked, inline }
    public enum ParseError: Error { case size, invalid }
    public enum Definition: Sendable { case count(FixtureCustomWidget), unsupported }
    public enum Reading: Equatable, Sendable { case value(Int), stale(Int), unknown }
    public let title: String
    public let field: Field
    public let layout: Layout
    public var provenance: SourceProvenance { .fixture }

    public static func parse(_ json: Data) throws -> Definition {
        guard json.count <= 1024 else { throw ParseError.size }
        guard let object = try JSONSerialization.jsonObject(with: json) as? [String: Any],
              Set(object.keys) == ["version", "type", "title", "field", "layout"],
              let version = object["version"] as? NSNumber,
              CFGetTypeID(version) != CFBooleanGetTypeID(), version.doubleValue == 1,
              let type = object["type"] as? String, !type.isEmpty, type.count <= 32,
              let title = object["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              title.count <= 48, !title.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              let field = object["field"] as? String,
              let layout = object["layout"] as? String else { throw ParseError.invalid }
        guard type == "count" else { return .unsupported }
        guard let binding = Field(rawValue: field), let staticLayout = Layout(rawValue: layout)
        else { throw ParseError.invalid }
        return .count(.init(title: title, field: binding, layout: staticLayout))
    }

    public func read(_ sample: WidgetSnapshot, at now: Date) -> Reading {
        guard sample.config.provenance == .fixture, sample.config.source == "homepage:queue",
              sample.issue == nil, case .statistics(let stats) = sample.value,
              let stat = stats.first(where: { $0.id == field.rawValue }),
              case .number(let n) = stat.value,
              let count = Int(exactly: n), count >= 0 else { return .unknown }
        return sample.isStale(at: now) ? .stale(count) : .value(count)
    }
}

import CoreFoundation
#if canImport(SwiftUI)
import SwiftUI

/// No networking, actions, providers, persistence, or application entry points.
public struct FixtureCustomWidgetPreview: View {
    let definition: FixtureCustomWidget.Definition
    let sample: WidgetSnapshot
    let now: Date

    public init(_ definition: FixtureCustomWidget.Definition, sample: WidgetSnapshot, now: Date) {
        self.definition = definition; self.sample = sample; self.now = now
    }

    public var body: some View {
        switch definition {
        case .unsupported:
            Text("Unsupported widget")
        case .count(let widget):
            let reading = widget.read(sample, at: now)
            VStack(alignment: .leading, spacing: 6) {
                if widget.layout == .stacked {
                    VStack(alignment: .leading) { Text(verbatim: widget.title); value(reading) }
                } else {
                    HStack { Text(verbatim: widget.title); value(reading) }
                }
                Text("Sample data").font(.caption)
                if case .stale = reading { Text("Last known · Stale").font(.caption) }
            }
        }
    }

    private func value(_ reading: FixtureCustomWidget.Reading) -> Text {
        switch reading {
        case .value(let count), .stale(let count): Text(count, format: .number)
        case .unknown: Text("Unavailable")
        }
    }
}
#endif
