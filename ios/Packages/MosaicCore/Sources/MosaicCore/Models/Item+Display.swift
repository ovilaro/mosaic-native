import Foundation

/// Derives the display snapshot from typed content (docs/data-contract.md §1.1).
///
/// One implementation, used at write time and whenever the payload changes; views
/// read only the stored snapshot.
public enum DisplayDerivation {
    public static func payload(_ payload: ItemPayload) throws -> DisplaySnapshot {
        switch payload.category {
        case .game:
            guard let game = try payload.decodedGame() else { throw PayloadError.missingContent }
            return Self.game(game)
        case .book:
            guard let content = try payload.decodedBook() else { throw PayloadError.missingContent }
            return Self.book(search: content.search, work: content.work, edition: content.edition)
        case nil:
            throw PayloadError.malformedEnvelope("category")
        }
    }

    // MARK: Games

    public static func game(_ game: IgdbGame) -> DisplaySnapshot {
        let name = nonEmpty(game.name) ?? "No title"

        var shortDesc = ""
        if let type = nonEmpty(game.gameType?.type) {
            shortDesc += " \(type)"
        }
        if let release = game.firstReleaseDate {
            shortDesc += " (\(year(release)))"
        } else if shortDesc.isEmpty {
            shortDesc = "No release date"
        } else {
            shortDesc += " (No release date)"
        }

        var thumbURL: URL?
        var coverURL: URL?
        if let raw = nonEmpty(game.cover?.url) {
            let full = raw.hasPrefix("https:") ? raw : "https:" + raw
            thumbURL = URL(string: replacingFirst(full, "thumb", "thumb_2x"))
            coverURL = URL(string: replacingFirst(full, "thumb", "cover_big_2x"))
        }

        var storyInfo: [LabeledValue] = []
        if let storyline = nonEmpty(game.storyline) {
            storyInfo.append(LabeledValue(label: "Storyline", value: storyline))
        }

        var itemInfo: [LabeledValue] = []
        append(&itemInfo, "Platforms", names(game.platforms))
        append(&itemInfo, "Game modes", names(game.gameModes))
        append(&itemInfo, "Genres", names(game.genres))
        append(&itemInfo, "Themes", names(game.themes))

        return DisplaySnapshot(
            name: name,
            shortDesc: shortDesc,
            thumbURL: thumbURL,
            coverURL: coverURL,
            summary: nonEmpty(game.summary),
            storyInfo: storyInfo,
            itemInfo: itemInfo
        )
    }

    // MARK: Books

    public static func book(
        search: OpenLibrarySearchDoc,
        work: OpenLibraryWork?,
        edition: OpenLibraryEdition?
    ) -> DisplaySnapshot {
        // The first edition inside the search document supplies name, authors, date
        // and cover; the detail edition supplies publisher/format/contributions.
        let first = search.editions?.docs?.first

        let name: String
        if let first, let title = nonEmpty(first.title) {
            if let subtitle = nonEmpty(first.subtitle) {
                name = "\(title): \(subtitle)"
            } else {
                name = title
            }
        } else {
            name = nonEmpty(search.title) ?? "No title"
        }

        let authors: [String]
        if let first {
            authors = (first.authorName ?? []).compactMap { nonEmpty($0) }
        } else {
            authors = (search.authorName ?? []).compactMap { nonEmpty($0) }
        }
        var shortDesc = authors.map { " \($0)," }.joined()

        let date: String?
        if let first {
            date = (first.publishDate ?? []).compactMap { nonEmpty($0) }.first
        } else {
            date = search.firstPublishYear.map(String.init)
        }
        shortDesc += " (\(date ?? "No publication date"))"

        var thumbURL: URL?
        var coverURL: URL?
        if let first {
            if let coverID = first.coverI {
                thumbURL = URL(string: "https://covers.openlibrary.org/b/id/\(coverID)-S.jpg")
                coverURL = URL(string: "https://covers.openlibrary.org/b/id/\(coverID)-L.jpg")
            } else if let key = first.key, key.hasPrefix("/books/") {
                let olid = String(key.dropFirst("/books/".count))
                if !olid.isEmpty {
                    thumbURL = URL(string: "https://covers.openlibrary.org/b/olid/\(olid)-S.jpg")
                    coverURL = URL(string: "https://covers.openlibrary.org/b/olid/\(olid)-L.jpg")
                }
            }
        }

        var summary = work?.description?.text?.trimmingCharacters(in: .whitespacesAndNewlines)
        if summary?.isEmpty == true {
            summary = nil
        }

        var storyInfo: [LabeledValue] = []
        var counts: [String: Int] = [:]
        for excerpt in work?.excerpts ?? [] {
            guard let text = nonEmpty(excerpt.excerpt) else { continue }
            let base: String
            if let comment = excerpt.comment?.trimmingCharacters(in: .whitespacesAndNewlines), !comment.isEmpty {
                base = comment
            } else {
                base = "Excerpt"
            }
            let count = (counts[base] ?? 0) + 1
            counts[base] = count
            storyInfo.append(
                LabeledValue(label: count == 1 ? base : "\(base) \(count)", value: text)
            )
        }
        if let sentence = nonEmpty(work?.firstSentence?.text) {
            storyInfo.append(LabeledValue(label: "First sentence", value: sentence))
        }
        if let subjects = joined(search.subject, separator: ", ") {
            storyInfo.append(LabeledValue(label: "Subjects", value: subjects))
        }

        var itemInfo: [LabeledValue] = []
        append(&itemInfo, "Publishers", joined(edition?.publishers, separator: ", "))
        for contributor in edition?.contributors ?? [] {
            if let role = nonEmpty(contributor.role), let person = nonEmpty(contributor.name) {
                itemInfo.append(LabeledValue(label: role, value: person))
            }
        }
        append(&itemInfo, "Format", nonEmpty(edition?.physicalFormat))
        append(
            &itemInfo,
            "Contributors",
            joined(edition?.contributions?.compactMap { $0.name }, separator: ", ")
        )
        append(&itemInfo, "ISBN", joined(first?.isbn, separator: ", "))
        append(&itemInfo, "Original title", nonEmpty(search.title))
        if let year = search.firstPublishYear {
            itemInfo.append(LabeledValue(label: "First publication", value: String(year)))
        }
        if let pages = search.numberOfPagesMedian {
            itemInfo.append(LabeledValue(label: "Pages", value: String(pages)))
        }
        append(&itemInfo, "Places", joined(search.place, separator: ", "))
        append(&itemInfo, "Characters", joined(search.person, separator: ", "))

        return DisplaySnapshot(
            name: name,
            shortDesc: shortDesc,
            thumbURL: thumbURL,
            coverURL: coverURL,
            summary: summary,
            storyInfo: storyInfo,
            itemInfo: itemInfo
        )
    }

    // MARK: Helpers

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return value
    }

    private static func joined(_ values: [String]?, separator: String) -> String? {
        guard let values else { return nil }
        let cleaned = values.compactMap { nonEmpty($0) }
        return cleaned.isEmpty ? nil : cleaned.joined(separator: separator)
    }

    private static func names(_ values: [IgdbNamed]?) -> String? {
        guard let values else { return nil }
        let cleaned = values.compactMap { nonEmpty($0.name) }
        return cleaned.isEmpty ? nil : cleaned.joined(separator: "\n")
    }

    private static func append(_ rows: inout [LabeledValue], _ label: String, _ value: String?) {
        if let value {
            rows.append(LabeledValue(label: label, value: value))
        }
    }

    private static func year(_ unixSeconds: Int) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let date = Date(timeIntervalSince1970: TimeInterval(unixSeconds))
        return calendar.component(.year, from: date)
    }

    private static func replacingFirst(_ string: String, _ target: String, _ replacement: String) -> String {
        guard let range = string.range(of: target) else { return string }
        var copy = string
        copy.replaceSubrange(range, with: replacement)
        return copy
    }
}
