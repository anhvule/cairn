import CoreSpotlight
import Foundation
import UniformTypeIdentifiers

/// Keeps Cairn notes in Core Spotlight beside the in-app semantic index.
enum SpotlightIndex {
    static let domain = "dev.cairn.notes"

    static func index(note: Note) {
        guard !note.text.isEmpty else {
            remove(noteID: note.id)
            return
        }
        let attributes = CSSearchableItemAttributeSet(contentType: .text)
        attributes.title = note.name
        attributes.textContent = note.text
        attributes.contentDescription = note.summary
        attributes.keywords = note.tags
        attributes.contentCreationDate = note.createdAt
        let item = CSSearchableItem(
            uniqueIdentifier: note.id.uuidString,
            domainIdentifier: domain,
            attributeSet: attributes
        )
        CSSearchableIndex.default().indexSearchableItems([item]) { _ in }
    }

    static func remove(noteID: Note.ID) {
        CSSearchableIndex.default().deleteSearchableItems(
            withIdentifiers: [noteID.uuidString]
        ) { _ in }
    }

    static func removeAll() {
        CSSearchableIndex.default().deleteSearchableItems(
            withDomainIdentifiers: [domain]
        ) { _ in }
    }
}