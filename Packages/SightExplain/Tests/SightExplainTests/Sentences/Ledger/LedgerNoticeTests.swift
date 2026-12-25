// SPDX-License-Identifier: Apache-2.0

@testable import SightExplain
import Testing

/// What stands in place of the day's connections when they cannot be shown (F4 and F2, Unavailable).
struct LedgerNoticeTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let notice: LedgerNotice
        let title: String
        let detail: String?

        var testDescription: String {
            title + " " + (detail ?? "")
        }
    }

    static let notShown = "Today's connections can't be shown yet."

    @Test(arguments: [
        Case(notice: .notVisibleYet, title: "Connections aren't visible yet.", detail: nil),
        Case(
            notice: .notRead,
            title: "Sight couldn't read today's connections.",
            detail: "It tries again every minute."
        ),
        Case(notice: .clearing, title: notShown, detail: "Sight is clearing stored data first."),
        Case(
            notice: .noRoom(needed: "1.2 GB"),
            title: notShown,
            detail: "Sight couldn't clear stored data: it needs about 1.2 GB of free space. "
                + "It tries again within the hour."
        ),
        Case(
            notice: .noRoom(needed: nil),
            title: notShown,
            detail: "Sight couldn't clear stored data: the disk has too little free space. "
                + "It tries again within the hour."
        ),
        Case(
            notice: .clearingFailed,
            title: notShown,
            detail: "Sight couldn't clear stored data. It tries again within the hour."
        ),
        Case(
            notice: .notOpened,
            title: "Sight couldn't open its stored data.",
            detail: "It tries again the next time it starts. Until then, no connections are recorded."
        ),
    ])
    func `each notice has its heading and says when the connections may be back`(_ given: Case) {
        #expect(given.notice.title.text == given.title)
        #expect(given.notice.detail?.text == given.detail)
    }

    /// Every reason a day comes without its past connections has a notice of its own, with the size as the pages write
    /// one.
    @Test func `each reason for a closed day has its notice`() {
        let formatter = LedgerWords.context.formatter
        let notices: [(PastClosed, LedgerNotice)] = [
            (.clearing, .clearing),
            (.noRoom(needed: 1_240_000_000), .noRoom(needed: "1.2 GB")),
            (.noRoom(needed: nil), .noRoom(needed: nil)),
            (.clearingFailed, .clearingFailed),
            (.notReadable, .notRead),
            (.notOpened, .notOpened),
        ]
        for (closed, notice) in notices {
            #expect(LedgerNotice(closed, formatter: formatter) == notice)
        }
    }
}
