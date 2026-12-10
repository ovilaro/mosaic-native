import Foundation

/// What a stored payload still has to fetch from Open Library (docs/ios-plan.md
/// §9.6). A game is always complete; a book may need its work, its edition, or
/// both. No OLIDs means there is nothing to fetch, not a failure.
public enum DetailNeeds: Equatable, Sendable {
    case none
    case book(workOLID: String?, editionOLID: String?)
}

public extension ItemPayload {
    /// The detail request for this payload, derived from the typed book content
    /// (docs/data-contract.md §1.1). The search document is the only source of
    /// the work key and the first edition key.
    func detailNeeds() throws -> DetailNeeds {
        switch category {
        case .game:
            return .none
        case .book:
            guard let book = try decodedBook() else {
                throw PayloadError.missingContent
            }
            let work = Self.olid(book.search.key, path: "works")
            let edition = Self.olid(book.search.editions?.docs?.first?.key, path: "books")
            guard work != nil || edition != nil else { return .none }
            return .book(workOLID: work, editionOLID: edition)
        case nil:
            throw PayloadError.malformedEnvelope("category")
        }
    }

    /// Detail arrival: writes the fetched documents into `book.work` and
    /// `book.edition` **verbatim**, then recomputes `display` (docs/ios-plan.md
    /// §5.3). Identity and the search document are untouched.
    func applying(_ detail: BookDetail) throws -> ItemPayload {
        guard category == .book, var book = raw["book"], book.objectValue != nil else {
            throw PayloadError.malformedEnvelope("book")
        }

        if let work = detail.work {
            book["work"] = work
        }
        if let edition = detail.edition {
            book["edition"] = edition
        }

        var updated = self
        updated.raw["book"] = book
        try updated.setDisplay(try DisplayDerivation.payload(updated))
        try updated.validate()
        return updated
    }

    /// `/works/OL…W` or `https://openlibrary.org/works/OL…W` → `OL…W`.
    private static func olid(_ key: String?, path: String) -> String? {
        guard
            var key = key?.trimmingCharacters(in: .whitespacesAndNewlines),
            !key.isEmpty
        else { return nil }

        let prefix = "/\(path)/"
        if let range = key.range(of: prefix) {
            key = String(key[range.upperBound...])
        } else if key.hasPrefix("\(path)/") {
            key = String(key.dropFirst(path.count + 1))
        } else {
            return nil
        }

        if let slash = key.firstIndex(of: "/") {
            key = String(key[..<slash])
        }
        return key.isEmpty ? nil : key
    }
}
