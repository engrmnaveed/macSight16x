// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import Testing

/// "Delete everything" (M6-16), word for word: its row, its question, and what the row says afterwards.
struct DeleteEverythingTextTests {
    typealias Leftovers = RecordStanding.Leftovers

    static let clearing = "Copies of things Sight deleted are still to be cleared from its files."
    static let noRoom = "Copies of things Sight deleted may still be in its files: the disk needs more free space to "
        + "clear them. Sight tries again while it's open."
    static let waiting = "Copies of things Sight deleted may still be in its files. Sight tries again while it's open."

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
        #expect(EraseFailure.other.text == "Nothing was deleted: Sight couldn't change its record. Quit Sight, open it "
            + "again, then try once more.")
        #expect(DeleteEverythingText.demoMode == "Demo mode deletes nothing.")
    }

    /// To quit and open Sight again frees no space, so that advice is not given where the disk is full.
    @Test func `with no room on the disk, the advice is to make some`() {
        #expect(EraseFailure.noRoom.text == "Nothing was deleted: the disk needs more free space for that. Free some "
            + "space, then try once more.")
        for failure in EraseFailure.allCases {
            #expect(failure.text.hasPrefix("Nothing was deleted: "))
            #expect(failure.text.contains("Quit Sight") == (failure == .other))
        }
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
        let deleted = "Last deleted today at \(Self.clock)."
        #expect(Self.line(.open(deleted: time, leftovers: nil)) == deleted)
        #expect(Self.line(.open(deleted: time, leftovers: .clearing)) == "\(deleted) \(Self.clearing)")
        #expect(Self.line(.open(deleted: time, leftovers: .noRoom)) == "\(deleted) \(Self.noRoom)")
        #expect(Self.line(.open(deleted: time, leftovers: .waiting)) == "\(deleted) \(Self.waiting)")
    }

    @Test func `an earlier day is named`() {
        let yesterday = SampleTime.at(9, 12).addingTimeInterval(-86400)
        #expect(Self.line(.open(deleted: yesterday, leftovers: nil)) == "Last deleted yesterday at \(Self.clock).")
    }

    /// Everything was deleted long ago and its copies are cleared. Then an app came to the list of browsers, or
    /// something went past its time, and copies of that are owed. The line must not say that the earlier deletion is
    /// unfinished, so its two parts are what each is alone.
    @Test(arguments: Leftovers.allCases)
    func `copies of something else say nothing of a deletion long ago`(leftovers: Leftovers) throws {
        let longAgo = SampleTime.at(9, 12).addingTimeInterval(-90 * 86400)
        let time = try #require(Self.line(.open(deleted: longAgo, leftovers: nil)))
        let copies = try #require(Self.line(.open(deleted: nil, leftovers: leftovers)))
        #expect(Self.line(.open(deleted: longAgo, leftovers: leftovers)) == "\(time) \(copies)")
        #expect(time.hasPrefix("Last deleted "))
        #expect(copies.hasPrefix("Copies of things Sight deleted "))
    }

    /// Something else than this act is owed, and everything was never deleted.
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

    /// As long as copies may be left, the line says so: the time alone would read as if nothing were. It never says
    /// that Sight clears them now, since the clean-up can be waiting for its turn.
    @Test(arguments: Leftovers.allCases)
    func `leftover copies are never left out`(leftovers: Leftovers) throws {
        for deleted in [nil, SampleTime.at(9, 12)] {
            let line = try #require(Self.line(.open(deleted: deleted, leftovers: leftovers)))
            #expect(line.contains("Copies of things Sight deleted"))
            #expect(!line.contains("clearing"))
        }
    }
}
