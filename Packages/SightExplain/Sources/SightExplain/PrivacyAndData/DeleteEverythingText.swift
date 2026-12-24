// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The words of "Delete everything" in Settings, Privacy and data (E5, M6-16), but for its question.
///
/// "Deleted" is said once the rows are gone. Copies can stay in the files for a while after that, and then the line
/// names them. No line says that everything is gone.
public enum DeleteEverythingText {
    /// The row's title (E5).
    public static let rowTitle = String(
        localized: "Delete everything",
        comment: "Settings, Privacy and data: title of the row that deletes all the app recorded."
    )

    /// What the row deletes, and what it leaves.
    public static let rowCaption = String(
        localized: """
        Deletes what Sight recorded for this account: what each program was connected to and when, agents' sessions, \
        and this Mac's vitals. Your settings and your list of browsers stay. This can't be undone.
        """,
        comment: "Settings, Privacy and data: caption of the row that deletes all the app recorded."
    )

    /// The row's button, which asks the question.
    public static let rowButton = String(
        localized: "Delete everything…",
        comment: "Settings, Privacy and data: button that asks whether to delete all the app recorded."
    )

    /// While it is deleted.
    public static let deleting = String(
        localized: "Deleting. This can take a few minutes.",
        comment: "Settings, Privacy and data: what the app recorded is being deleted."
    )

    /// It failed, and all of it is still there.
    public static let nothingDeleted = String(
        localized: """
        Nothing was deleted: Sight couldn't change its record. Quit Sight, open it again, then try once more.
        """,
        comment: "Settings, Privacy and data: deleting all the app recorded failed, and everything is still there."
    )

    /// In demo mode, where the button is off.
    public static let demoMode = String(
        localized: "Demo mode deletes nothing.",
        comment: "Settings, Privacy and data: why the button that deletes everything is off in demo mode."
    )

    /// What the row says of the record as it stands, or `nil` where there is nothing to say.
    public static func line(_ standing: RecordStanding, now: Date, formatter: SightFormatter) -> String? {
        switch standing {
        case .opening:
            return Words.opening
        case .notOpen:
            return Words.notOpen
        case let .open(deleted, leftovers):
            let time = deleted.flatMap { moment($0, now: now, formatter) }
            guard let leftovers else { return time.map(Words.lastDeleted) }
            let left = Words.leftovers(leftovers)
            guard let time else { return left }
            return "\(Words.deleted(time)) \(left)"
        }
    }

    /// "today at 9:12 AM", or `nil` for a time that can't be shown.
    private static func moment(_ date: Date, now: Date, _ formatter: SightFormatter) -> String? {
        let day = formatter.day(date, now: now, context: .middleOfSentence)
        let clock = formatter.clockTime(date)
        guard day != SightFormatter.placeholder, clock != SightFormatter.placeholder else { return nil }
        return WhenPhrase.dayAtTime.text(day, clock)
    }
}

private enum Words {
    static let opening = String(
        localized: "Sight is opening its record.",
        comment: "Settings, Privacy and data: nothing can be deleted yet, since the database is still being opened."
    )
    static let notOpen = String(
        localized: """
        Sight couldn't open its record, so nothing can be deleted from here. Quit Sight and open it again.
        """,
        comment: "Settings, Privacy and data: nothing can be deleted, since the database could not be opened."
    )

    static func lastDeleted(_ time: String) -> String {
        String(
            localized: "Last deleted \(time).",
            comment: "Settings, Privacy and data: when everything was last deleted, as in “today at 9:12 AM”."
        )
    }

    static func deleted(_ time: String) -> String {
        String(
            localized: "Deleted \(time).",
            comment: """
            Settings, Privacy and data: when everything was deleted, as in “today at 9:12 AM”. A sentence about \
            leftover copies follows.
            """
        )
    }

    static func leftovers(_ leftovers: RecordStanding.Leftovers) -> String {
        switch leftovers {
        case .clearing: clearing
        case .noRoom: noRoom
        case .waiting: waiting
        }
    }

    private static let clearing = String(
        localized: "Sight is still clearing leftover copies from its files.",
        comment: "Settings, Privacy and data: copies of what was deleted are still being cleared from the files."
    )
    private static let noRoom = String(
        localized: """
        Leftover copies may still be in Sight's files: the disk needs more free space to clear them. Sight tries again \
        while it's open.
        """,
        comment: "Settings, Privacy and data: copies of what was deleted can't be cleared, for lack of disk space."
    )
    private static let waiting = String(
        localized: "Leftover copies may still be in Sight's files. Sight tries again while it's open.",
        comment: "Settings, Privacy and data: copies of what was deleted could not be cleared yet."
    )
}
