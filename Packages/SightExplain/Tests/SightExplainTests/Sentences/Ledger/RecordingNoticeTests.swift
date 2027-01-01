// SPDX-License-Identifier: Apache-2.0

@testable import SightExplain
import Testing

struct RecordingNoticeTests {
    @Test func `only a known cause is named and the shared detail always follows it`() {
        let common = "Sight isn't adding to the record, but vitals are still live."
        let notices: [RecordingNotice: (String, String?)] = [
            .opening: ("Sight is opening its record.", nil),
            .anotherCopy: (
                "This copy of Sight isn't recording.",
                "Another copy was already open, so this one only shows live vitals."
            ),
            .copyUnknown: (
                "This copy of Sight isn't recording.",
                "Sight couldn't tell whether another copy was open, so this one only shows live vitals."
            ),
            .notOpened: ("Sight couldn't open its stored data.", common),
            .newer: ("Sight couldn't open its stored data.", "A newer version of Sight saved this record. " + common),
            .damage: ("Sight couldn't open its stored data.", "The record may be damaged. " + common),
            .paused: ("Sight isn't recording new connections.", nil),
            .lists: (
                "Sight isn't recording new connections.",
                "It couldn't read the lists it needs to recognize agents and browsers."
            ),
            .held: ("Sight isn't recording new connections.", "It can't use the new list of browsers yet."),
            .heldLong: (
                "Sight isn't recording new connections.",
                "It still can't use the new list of browsers. Recording may not resume on its own."
            ),
            .writeFailed: (
                "Sight isn't recording new connections.",
                "Sight keeps trying, but there may be gaps in the record."
            ),
            .clearing: ("Today's connections can't be shown yet.", "Sight is clearing stored data first."),
            .deleting: ("Today's connections can't be shown yet.", "Sight is clearing stored data first."),
            .clearingFailed: (
                "Today's connections can't be shown yet.",
                "Sight couldn't clear stored data. It tries again within the hour."
            ),
            .noRoom(needed: "1.2 GB"): (
                "Today's connections can't be shown yet.",
                "Sight couldn't clear stored data: it needs about 1.2 GB of free space. It tries again within the hour."
            ),
        ]
        for (notice, (title, detail)) in notices {
            #expect(notice.title == title && notice.detail == detail)
            #expect(notice.line == [title, detail].compactMap { $0 }.joined(separator: " "))
        }
    }
}
