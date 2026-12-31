import Foundation
import os

/// Visible in Instruments → Foundation Models when Cairn calls the language model.
enum ModelSignpost {
    private static let log = OSLog(subsystem: "dev.cairn", category: "LanguageModel")

    static func begin(_ name: StaticString) -> OSSignpostID {
        let id = OSSignpostID(log: log)
        os_signpost(.begin, log: log, name: name, signpostID: id)
        return id
    }

    static func end(_ name: StaticString, id: OSSignpostID) {
        os_signpost(.end, log: log, name: name, signpostID: id)
    }
}