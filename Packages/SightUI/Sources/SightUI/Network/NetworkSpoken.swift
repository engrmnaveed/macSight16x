// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What VoiceOver reads for the destinations ledger, and the help tags of the cells that can be cut (views.md §15.3).
/// The views attach these and compose nothing themselves, so each is pinned word for word by `NetworkSpokenTests`.
enum NetworkSpoken {
    /// A row, as one element: its cells in column order from the plain readings, the category first on every row
    /// whether or not the row names it on screen, since a row read alone has no group above it ("Package registries,
    /// PyPI, Python Software Foundation, Used by Claude Code, Data today 2.1 MB, First seen Seen before, In scope").
    /// The marks are not read: Used by names the users.
    static func row(_ row: NetworkRow) -> SpokenElement {
        let words = [row.group.title, row.title.spoken] + (row.detail.map { [$0.spoken] } ?? []) + [
            NetworkText.labelled(NetworkText.columnUsedBy, row.users.spoken),
            NetworkText.labelled(NetworkText.columnData, row.data.text),
            NetworkText.labelled(NetworkText.columnFirstSeen, row.firstSeen),
            row.statusText,
        ]
        return SpokenElement(label: VitalsText.listing(words))
    }

    /// A column's title, a header: its words.
    static func header(_ title: String) -> SpokenElement {
        SpokenElement(label: title)
    }

    /// Why there is no ledger, as one element: its title, then its detail where it has one.
    static func unavailable(_ words: NetworkUnavailable) -> SpokenElement {
        SpokenElement(label: [words.title, words.detail].compactMap(\.self).joined(separator: " "))
    }

    /// A day with nothing to list, as one element: its title, its detail, then each thing that may have been missed and
    /// whose processes it covers, so that "nothing" is never heard without them.
    static func empty(_ words: NetworkEmpty) -> SpokenElement {
        let covers = words.covers.map { scope in
            let line = DropdownSpoken.covers(scope)
            return NetworkText.labelled(line.label, line.value)
        }
        let sentences = [words.title, words.detail].compactMap(\.self) + words.notes + [covers].compactMap(\.self)
        return SpokenElement(label: sentences.joined(separator: " "))
    }

    /// The help tags of a row's cells that can be cut: each one's whole plain reading, never the drawn text, the same
    /// words VoiceOver gets. A service and its owner share one line and one tag.
    static func help(_ row: NetworkRow) -> NetworkHelp {
        let service = row.detail.map { VitalsText.listing([row.title.spoken, $0.spoken]) } ?? row.title.spoken
        return NetworkHelp(
            service: service,
            title: row.title.spoken,
            detail: row.detail?.spoken,
            users: row.users.spoken,
            firstSeen: row.firstSeen,
            status: row.statusText
        )
    }
}

/// The help tags of a destinations row's cells (`NetworkSpoken.help`).
struct NetworkHelp: Equatable {
    /// The title and its second line, as the Service cell of a service's row has them, on one line.
    let service: String
    /// The title alone, for a row whose second line is a line of its own.
    let title: String
    /// The second line alone.
    let detail: String?
    /// Who used the destination.
    let users: String
    /// The First seen cell's words.
    let firstSeen: String
    /// The status's word.
    let status: String
}
