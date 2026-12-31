import CoreSpotlight
import Foundation
import UniformTypeIdentifiers

/// Keeps notes in Core Spotlight beside Cairn's own index, under one domain
/// identifier so that they can be removed together.
@MainActor
public struct SpotlightIndex {
    let domain: String
    private let save: ([CSSearchableItem]) -> Void
    private let delete: ([String]) -> Void
    /// Removes everything under `domain`, then calls back, also when it failed.
    private let clear: (@escaping @MainActor () -> Void) -> Void

    init(
        domain: String,
        save: @escaping ([CSSearchableItem]) -> Void,
        delete: @escaping ([String]) -> Void,
        clear: @escaping (@escaping @MainActor () -> Void) -> Void
    ) {
        self.domain = domain
        self.save = save
        self.delete = delete
        self.clear = clear
    }

    public init(domain: String = "dev.cairn.notes") {
        self.init(
            domain: domain,
            save: { CSSearchableIndex.default().indexSearchableItems($0) { _ in } },
            delete: { CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: $0) { _ in } },
            clear: { done in
                CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in
                    Task { @MainActor in done() }
                }
            })
    }

    /// Starts over, so that nothing stays from notes that are gone. `notes` is
    /// read after the clearing: a note may be captured or deleted meanwhile.
    func rebuild(_ notes: @escaping @MainActor () -> [Note]) {
        clear { index(notes()) }
    }

    func index(_ notes: [Note]) {
        let items = notes.filter { !$0.text.isEmpty }.map(item)
        if !items.isEmpty { save(items) }
    }

    /// Brings Spotlight up to date with a note that may have changed.
    func update(from old: Note, to new: Note) {
        guard new.text != old.text || new.name != old.name
            || new.summary != old.summary || new.tags != old.tags else { return }
        if new.text.isEmpty { remove(new.id) } else { index([new]) }
    }

    func remove(_ id: Note.ID) {
        delete([id.uuidString])
    }

    private func item(for note: Note) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: .text)
        attributes.title = note.name
        attributes.textContent = note.text
        attributes.contentDescription = note.summary
        attributes.keywords = note.tags
        attributes.contentCreationDate = note.createdAt
        return CSSearchableItem(
            uniqueIdentifier: note.id.uuidString,
            domainIdentifier: domain,
            attributeSet: attributes)
    }
}
