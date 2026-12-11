import Foundation

/// Keeps one spelling per tag, so "budget" and "Budgets" don't both exist.
enum Tags {
    /// The most tags Enrichment gives a note.
    static let cap = 3

    /// The model's suggestions, tidied, spelled like an existing tag where one
    /// matches, without repeats and no more than `cap`.
    static func reconcile(_ suggested: [String], with existing: [String]) -> [String] {
        var result: [String] = []
        for tag in suggested.map(tidy) where !tag.isEmpty {
            let match = existing.first { isSame($0, tag) } ?? tag.lowercased()
            if !result.contains(where: { isSame($0, match) }) {
                result.append(match)
            }
        }
        return Array(result.prefix(cap))
    }

    /// The person's own tags: kept as typed, apart from tidying, repeats, and
    /// reusing the spelling of an existing tag that differs only in case.
    static func edited(_ tags: [String], with existing: [String]) -> [String] {
        var result: [String] = []
        for tag in tags.map(tidy) where !tag.isEmpty {
            let match = existing.first { $0.caseInsensitiveCompare(tag) == .orderedSame } ?? tag
            if !result.contains(where: { $0.caseInsensitiveCompare(match) == .orderedSame }) {
                result.append(match)
            }
        }
        return result
    }

    /// Every tag in use, most used first.
    static func byUse(_ tagLists: [[String]]) -> [String] {
        var uses: [String: Int] = [:]
        for tags in tagLists {
            for tag in tags {
                uses[tag, default: 0] += 1
            }
        }
        return uses.keys.sorted { (-uses[$0]!, $0) < (-uses[$1]!, $1) }
    }

    private static func tidy(_ tag: String) -> String {
        tag.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "#,")))
    }

    /// True when two tags differ only in case, accents, spacing, hyphens or an
    /// English plural ending.
    private static func isSame(_ a: String, _ b: String) -> Bool {
        let (a, b) = (key(a), key(b))
        return a == b || isPlural(a, of: b) || isPlural(b, of: a)
    }

    private static func key(_ tag: String) -> String {
        tag.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { $0.isWhitespace || $0 == "-" || $0 == "_" }
            .joined(separator: " ")
    }

    private static func isPlural(_ plural: String, of singular: String) -> Bool {
        // Words that look like a plural of another tag but aren't.
        guard singular.count >= 3, !["news"].contains(plural) else { return false }
        if plural == singular + "s" { return true }
        if plural == singular + "es" {
            return ["s", "x", "z", "ch", "sh"].contains { singular.hasSuffix($0) }
        }
        return singular.hasSuffix("y") && plural == singular.dropLast() + "ies"
    }
}
