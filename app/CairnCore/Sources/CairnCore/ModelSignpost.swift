import Foundation
import os

/// Marks every language model call as an interval, for Instruments' os_signpost
/// track beside the Foundation Models one. Each call to the model needs one.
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