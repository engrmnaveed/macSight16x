// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import Testing

/// "Delete everything" (M6-16), word for word: its row, its question, and what the row says afterwards.
struct DeleteEverythingTextTests {
    typealias Leftovers = RecordStanding.Leftovers

    static let clearing = "Sight is still clearing leftover copies from its files."
    static let noRoom = "Leftover copies may still be in Sight's files: the disk needs more free space to clear them. "
        + "Sight tries again while it's open."
    static let waiting = "Leftover copies may still be in Sight's files. Sight tries again while it's open."

    /// 9:12 AM, with the space the system puts in it.
    static let clock = Formats.formatter.clockTime(SampleTime.at(9, 12))

    static func line(_ standing: RecordStanding) -> String? {
        DeleteEverythingText.line(standing, now: SampleTime.now, formatter: Formats.formatter)
    }

    @Test func `the row says what goes and what stays`() {
        #expect(DeleteEverythingText.rowTitle == "Delete everything")
        #expect(DeleteEverythingText.rowCaption == "Deletes what Sight recorded for this account: what each program "
            + "was connected to and when, agents' sessions, and this Mac's vitals. Your settings and your list of "
            + "browsers stay. This can't be undone.")
        #expect(DeleteEverythingText.rowButton == "Delete everything…")
    }

    @Test func `the question names what goes and all that stays before the act`() {
        let question = DeleteEverythingQuestion()
        #expect(question.title == "Delete everything Sight recorded?")
        #expect(question.lines == [
            "What each program was connected to and when, agents' sessions, and this Mac's vitals are deleted for "
                + "this account. Sight starts again from now.",
            "Your settings and your list of browsers stay. Sight also keeps the time you did this.",
            "This can't be undone. A backup made earlier may still have a copy.",
        ])
        #expect(question.confirm == "Delete everything")
        #expect(question.cancel == "Cancel")
    }

    @Test func `while it deletes, when it failed, and in demo mode`() {
        #expect(DeleteEverythingText.deleting == "Deleting. This can take a few minutes.")
        #expect(DeleteEverythingText.nothingDeleted == "Nothing was deleted: Sight couldn't change its record. Quit "
            + "Sight, open it again, then try once more.")
        #expect(DeleteEverythingText.demoMode == "Demo mode deletes nothing.")
    }

    @Test func `a record that is not open says why nothing can be deleted`() {
        #expect(Self.line(.opening) == "Sight is opening its record.")
        #expect(Self.line(.notOpen) == "Sight couldn't open its record, so nothing can be deleted from here. Quit "
            + "Sight and open it again.")
    }

    @Test func `a record that nobody deleted says nothing`() {
        #expect(Self.line(.open(deleted: nil, leftovers: nil)) == nil)
    }

    @Test func `after deleting, the time, and what may be left in the files`() {
        let time = SampleTime.at(9, 12)
        #expect(Self.line(.open(deleted: time, leftovers: nil)) == "Last deleted today at \(Self.clock).")
        let deleted = "Deleted today at \(Self.clock)."
        #expect(Self.line(.open(deleted: time, leftovers: .clearing)) == "\(deleted) \(Self.clearing)")
        #expect(Self.line(.open(deleted: time, leftovers: .noRoom)) == "\(deleted) \(Self.noRoom)")
        #expect(Self.line(.open(deleted: time, leftovers: .waiting)) == "\(deleted) \(Self.waiting)")
    }

    @Test func `an earlier day is named`() {
        let yesterday = SampleTime.at(9, 12).addingTimeInterval(-86400)
        #expect(Self.line(.open(deleted: yesterday, leftovers: nil)) == "Last deleted yesterday at \(Self.clock).")
    }

    /// Something else than this act is owed, such as the past of an app that came to the list of browsers.
    @Test func `leftover copies with no time are named alone`() {
        #expect(Self.line(.open(deleted: nil, leftovers: .clearing)) == Self.clearing)
        #expect(Self.line(.open(deleted: nil, leftovers: .noRoom)) == Self.noRoom)
        #expect(Self.line(.open(deleted: nil, leftovers: .waiting)) == Self.waiting)
    }

    @Test func `a time that can't be shown is left out, and never the leftover copies`() {
        let never = Date(timeIntervalSince1970: .infinity)
        #expect(Self.line(.open(deleted: never, leftovers: nil)) == nil)
        #expect(Self.line(.open(deleted: never, leftovers: .clearing)) == Self.clearing)
    }

    /// As long as copies may be left, the line says so: "Last deleted" alone would read as if nothing were.
    @Test(arguments: Leftovers.allCases)
    func `leftover copies are never left out`(leftovers: Leftovers) throws {
        for deleted in [nil, SampleTime.at(9, 12)] {
            let line = try #require(Self.line(.open(deleted: deleted, leftovers: leftovers)))
            #expect(line.contains("leftover copies") || line.contains("Leftover copies"))
            #expect(!line.contains("Last deleted"))
        }
    }
}
