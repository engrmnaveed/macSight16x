// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// "What Sight keeps": where its record is, how long each thing stays in it, and what outlasts that (M6-04).
///
/// It says all that Settings says (`KeepingRow`), in the same words, and what Settings leaves to it (views.md §20.6).
enum HelpKeeps {
    static func sections(_ facts: HelpFacts, _ formatter: SightFormatter) -> [HelpSection] {
        let looks = facts.looks != nil
        let hasTab = facts.hasPrivacyAndData
        return [
            HelpSection(nil, [
                .text(Words.place), .place("~/\(UninstallNotice.recordFolder)"), .text(Words.whoCanOpenIt),
            ]),
            HelpSection(PrivacyAndDataText.keeping, Row.allCases.map { row($0, looks: looks, formatter) }),
            HelpSection(Words.longer, [
                .text(PrivacyAndDataText.keepingNote),
                .text(Words.notAtTheStart(formatter.duration(HelpClearing.quietStart))),
                .text(Words.everyWeek(formatter.retention(KeptRecord.connections.time)), if: looks),
                .text(Words.away(
                    longerThan: formatter.duration(HelpClearing.longestPause),
                    upTo: formatter.duration(HelpClearing.longestStay)
                ), if: looks),
                .text(Words.clock),
            ]),
            HelpSection(PrivacyAndDataText.browsers, [
                .text(Words.whichAreBrowsers, if: looks && hasTab), .text(Words.joiningTheList, if: looks && hasTab),
            ]),
            HelpSection(DeleteEverythingText.rowTitle, [
                .text(Words.whereToDelete, if: hasTab),
                .text(DeleteEverythingText.rowCaption, if: hasTab),
                .text(Words.whatStays, if: hasTab),
                .text(Words.copies, if: hasTab),
            ]),
        ].compactMap(\.self)
    }
}

extension HelpKeeps {
    /// A row of the times.
    enum Row: Sendable, Hashable, CaseIterable {
        /// The vitals by the minute.
        case days
        /// What names a place or a folder.
        case month
        /// The totals by the minute, and what is kept as long as they are.
        case monthAndDay
        /// What names no place.
        case year
        /// What is never stored.
        case neverStored

        /// The row of the same time in Settings, or `nil` where it has none.
        var inSettings: KeepingRow.Span? {
            switch self {
            case .days: nil
            case .month: .month
            case .monthAndDay: .monthAndDay
            case .year: .year
            case .neverStored: .neverStored
            }
        }
    }

    /// A row, or `nil` where the copy keeps nothing for that long. What Settings says of the same time comes first.
    static func row(_ row: Row, looks: Bool, _ formatter: SightFormatter) -> HelpBlock? {
        // A kind that is kept for the row's time, and what the row says that Settings does not.
        let kept: (kind: KeptRecord, said: [String?]) = switch row {
        case .days: (.vitalsMinutes, [Words.vitalsMinutes])
        case .month: (.connections, [])
        case .monthAndDay: (.vitalsQuarterHours, [looks ? Words.sessionPrograms : nil, Words.vitalsQuarters])
        case .year: (.vitalsHours, [looks ? nil : Words.vitalsHours])
        case .neverStored: (.browsersPlaces, [])
        }
        // The rows of Settings are written for a Sight that looks at connections.
        let listed = looks ? KeepingRow.rows(formatter: formatter).first { $0.id == row.inSettings } : nil
        let said = ([listed?.text] + kept.said).compactMap(\.self)
        guard !said.isEmpty else { return nil }
        return .row(name: listed?.title ?? formatter.retention(kept.kind.time), text: said.joined(separator: " "))
    }
}

extension KeptRecord {
    /// The help page's row that says how long this kind is kept. A new kind does not build before it has one.
    var helpRow: HelpKeeps.Row {
        switch self {
        case .vitalsMinutes: .days
        case .connections, .contacts, .sessionDetails: .month
        case .connectionMinutes, .sessionPrograms, .vitalsQuarterHours: .monthAndDay
        case .connectionHours, .sessions, .coverage, .vitalsHours: .year
        case .browsersPlaces: .neverStored
        }
    }
}

/// When Sight clears out what is past its time, as far as the help page says it (store.md §15.11).
///
/// The store goes by times of its own, which it keeps to itself. A test of `SightStore` holds these to them.
public enum HelpClearing {
    /// How long after a start nothing is cleared out, since the Mac's clock may still be put right.
    public static let quietStart: Duration = .seconds(15 * 60)

    /// How long Sight can be off and still clear out each thing the first day after its time.
    public static let longestPause: Duration = .seconds(8 * 86400)

    /// How long a connection can stay where Sight is off for longer, besides the time it was off.
    public static let longestStay: Duration = .seconds(56 * 86400)

    /// How many weeks of daily use it takes to clear out what is left after a long time off.
    public static let weeksAfterALongTimeOff = 2
}

private enum Words {
    static let place = String(
        localized: "Sight keeps its record on this Mac, in your Library folder. Each account on this Mac has its own.",
        comment: "Help, What Sight keeps: the first sentences. The folder's path stands under them."
    )
    static let whoCanOpenIt = String(
        localized: """
        Its files are set so that only your account can open them. An administrator can get around that. Sight \
        doesn't encrypt them. If FileVault is on, they're encrypted with the rest of the disk.
        """,
        comment: "Help, What Sight keeps: the files of the app's record. FileVault is macOS's disk encryption."
    )

    // MARK: The times

    static let vitalsMinutes = String(
        localized: "This Mac's vitals, minute by minute.",
        comment: "Help, What Sight keeps: what is kept for 2 days."
    )
    static let sessionPrograms = String(
        localized: "Where the program of each agent's session is on this Mac.",
        comment: "Help, What Sight keeps: also kept for 31 days."
    )
    static let vitalsQuarters = String(
        localized: "This Mac's vitals, every quarter of an hour.",
        comment: "Help, What Sight keeps: also kept for 31 days."
    )
    static let vitalsHours = String(
        localized: "This Mac's vitals, hour by hour.",
        comment: "Help, What Sight keeps: what is kept for a year by a copy that sees no connections."
    )

    // MARK: What stays longer

    static let longer = String(
        localized: "When things stay longer",
        comment: "Help, What Sight keeps: heading, what is kept past its time."
    )

    static func notAtTheStart(_ time: String) -> String {
        String(
            localized: """
            It never does so in the first \(time) after it starts. Where Sight never runs that long at a time, nothing \
            is cleared out, however old it is.
            """,
            comment: """
            Help, What Sight keeps: after the sentence that the app clears things out once a day. The argument is a \
            time, as in “15 min”.
            """
        )
    }

    static func everyWeek(_ time: String) -> String {
        String(
            localized: """
            If Sight runs at least once a week, for longer than that, a connection goes the first day it runs after \
            the \(time) are over.
            """,
            comment: "Help, What Sight keeps: when old connections go. The argument is a time, as in “30 days”."
        )
    }

    static func away(longerThan pause: String, upTo stay: String) -> String {
        String(
            localized: """
            If Sight is off for more than \(pause) at a time, connections can stay for up to \(stay) and the longest \
            time it was off. After a year off, those from before are gone after about \
            \(HelpClearing.weeksAfterALongTimeOff) weeks of daily use.
            """,
            comment: """
            Help, What Sight keeps: connections on a Mac that seldom runs the app. The arguments are two times, as in \
            “8 days” and “56 days”, and a number of weeks, 2.
            """
        )
    }

    static let clock = String(
        localized: "All of this goes by your Mac's clock.",
        comment: "Help, What Sight keeps: after the sentences about when things are deleted."
    )

    // MARK: Browsers

    static let whichAreBrowsers = String(
        localized: """
        Sight treats an app as a browser if it's on Sight's own list, if it's your default browser, or if you add it \
        in Settings, under Privacy and data.
        """,
        comment: "Help, What Sight keeps. “Privacy and data” is the name of a tab in the app's Settings."
    )
    static let joiningTheList = String(
        localized: """
        When an app joins the browsers, Sight clears what it was connected to before, unless an agent opened it. That \
        can't be undone. It's so too if you make an app your default browser by mistake and change it back.
        """,
        comment: "Help, What Sight keeps, under “Browsers”."
    )

    // MARK: Delete everything

    static let whereToDelete = String(
        localized: "The button is in Settings, under Privacy and data.",
        comment: "Help, What Sight keeps, under “Delete everything”, before what the button does."
    )
    static let whatStays = String(
        localized: """
        Sight also keeps the time you did this, and a count of how many changes it has ever recorded. The count says \
        nothing of what they were.
        """,
        comment: "Help, What Sight keeps, under “Delete everything”: after what the button does."
    )
    static let copies = String(
        localized: """
        A backup made earlier may still have a copy. An SSD can hold on to old data until it needs the room, and \
        Sight can't clear it there. With FileVault on, that data is encrypted.
        """,
        comment: "Help, What Sight keeps, under “Delete everything”. FileVault is macOS's disk encryption."
    )
}
