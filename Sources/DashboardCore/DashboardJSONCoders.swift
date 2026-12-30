import Foundation

/// Per-thread reusable JSON coders for hot-path `DashboardCore` persistence and inspection.
/// Using `Thread.current.threadDictionary` avoids lock contention while staying Swift 6 `Sendable`-clean
/// across both Darwin and Linux.
enum DashboardJSONCoders {
    private static let decoderKey = "DashboardCore.JSONCoders.decoder"
    private static let encoderKey = "DashboardCore.JSONCoders.encoder"
    private static let sortedEncoderKey = "DashboardCore.JSONCoders.sortedEncoder"
    private static let prettySortedEncoderKey = "DashboardCore.JSONCoders.prettySortedEncoder"

    static var decoder: JSONDecoder {
        if let existing = Thread.current.threadDictionary[decoderKey] as? JSONDecoder {
            return existing
        }
        let created = JSONDecoder()
        Thread.current.threadDictionary[decoderKey] = created
        return created
    }

    static var encoder: JSONEncoder {
        if let existing = Thread.current.threadDictionary[encoderKey] as? JSONEncoder {
            return existing
        }
        let created = JSONEncoder()
        Thread.current.threadDictionary[encoderKey] = created
        return created
    }

    static var sortedEncoder: JSONEncoder {
        if let existing = Thread.current.threadDictionary[sortedEncoderKey] as? JSONEncoder {
            return existing
        }
        let created = JSONEncoder()
        created.outputFormatting = [.sortedKeys]
        Thread.current.threadDictionary[sortedEncoderKey] = created
        return created
    }

    static var prettySortedEncoder: JSONEncoder {
        if let existing = Thread.current.threadDictionary[prettySortedEncoderKey] as? JSONEncoder {
            return existing
        }
        let created = JSONEncoder()
        created.outputFormatting = [.prettyPrinted, .sortedKeys]
        Thread.current.threadDictionary[prettySortedEncoderKey] = created
        return created
    }
}
