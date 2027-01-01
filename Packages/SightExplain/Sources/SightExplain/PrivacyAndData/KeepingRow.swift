// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One row of "How long Sight keeps things" in Settings, Privacy and data (M6-16): a time, and all that is kept for it.
///
/// The rows go by time and not by kind, since a row for each kind would be a long list in Sight's own words. Each time
/// is read from `KeptRecord`, where the store reads it too.
public struct KeepingRow: Sendable, Hashable, Identifiable {
    /// Which row it is, in the order drawn.
    public enum Span: Sendable, Hashable, CaseIterable {
        /// What names a place or a folder.
        case month
        /// The totals by the minute.
        case monthAndDay
        /// What names no place.
        case year
        /// What Sight leaves out when it recognizes a browser in time.
        case neverStored
    }

    /// Which row it is.
    public let id: Span

    /// For how long: "30 days".
    public let title: String

    /// What is kept for that long.
    public let text: String

    /// The rows, in the order drawn.
    public static func rows(formatter: SightFormatter) -> [KeepingRow] {
        Span.allCases.map { KeepingRow(id: $0, title: title($0, formatter), text: text($0, formatter)) }
    }

    private static func title(_ span: Span, _ formatter: SightFormatter) -> String {
        switch span {
        case .month: formatter.retention(KeptRecord.connections.time)
        case .monthAndDay: formatter.retention(KeptRecord.connectionMinutes.time)
        case .year: formatter.retention(KeptRecord.connectionHours.time)
        case .neverStored: Words.neverStored
        }
    }

    private static func text(_ span: Span, _ formatter: SightFormatter) -> String {
        switch span {
        case .month: Words.month
        case .monthAndDay: Words.monthAndDay
        case .year: Words.year(vitals: formatter.retention(KeptRecord.vitalsQuarterHours.time))
        case .neverStored: Words.browsers(time: formatter.retention(KeptRecord.browsersPlaces.time))
        }
    }
}

extension KeptRecord {
    /// Where a person reads how long a kind is kept.
    enum Telling: Hashable {
        /// It is named in a row, and the row's time is its own.
        case row(KeepingRow.Span)
        /// A row's sentence says its time beside the row's own.
        case sentence(KeepingRow.Span)
        /// Only the help page and the documents say it.
        case helpPage
    }

    /// Where a person reads how long this kind is kept. A new kind does not build before it has a place.
    var told: Telling {
        switch self {
        case .connections, .contacts, .sessionDetails: .row(.month)
        case .connectionMinutes: .row(.monthAndDay)
        case .connectionHours, .sessions, .coverage, .vitalsHours: .row(.year)
        case .vitalsQuarterHours: .sentence(.year)
        case .browsersPlaces: .sentence(.neverStored)
        case .vitalsMinutes, .sessionPrograms: .helpPage
        }
    }
}

/// The rows' words. None says that a program made a connection or reached a place: Sight sees that the two are
/// connected, and not which of them began it. Nor does one say that these are all there were: this version looks at
/// intervals, and a connection that is over before the next look is never seen.
private enum Words {
    static let neverStored = String(
        localized: "Not stored",
        comment: "Settings, Privacy and data: title of the row for what the app does not keep, where others say a time."
    )
    static let month = String(
        localized: """
        Each connection Sight saw: which program, what it was connected to, and when. The folder each agent's session \
        ran in. When Sight first and last saw that a program was connected to a place, counted from the last time.
        """,
        comment: "Settings, Privacy and data: what is kept for 30 days."
    )
    static let monthAndDay = String(
        localized: """
        How many of each program's connections Sight saw, minute by minute, and what the program was connected to.
        """,
        comment: "Settings, Privacy and data: what is kept for 31 days."
    )

    static func year(vitals time: String) -> String {
        String(
            localized: """
            How many of each program's connections Sight saw, hour by hour, and never an address. Agents' sessions. \
            This Mac's vitals, by the hour after \(time). When Sight was looking.
            """,
            comment: "Settings, Privacy and data: what is kept for a year. The argument is a time, as in “31 days”."
        )
    }

    static func browsers(time: String) -> String {
        String(
            localized: """
            What the apps on your list of browsers are connected to, unless an agent opened them. Sight holds it in \
            memory for up to \(time) after a connection ends. If Sight doesn't recognize a browser in time, an \
            address can still be stored.
            """,
            comment: """
            Settings, Privacy and data: what is not stored. “Them” are the apps on the list. The argument is a \
            time, as in “10 min”.
            """
        )
    }
}
