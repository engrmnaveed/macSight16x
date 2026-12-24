// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// The one rule for the mark beside an actor's name (`Subject.shownKind`): it says no more than the name's own words.
/// `InspectorActorTests` and `HoldTextTests` hold the same of the inspector and of the hold prompt.
struct SubjectShownKindTests {
    @Test func `a subject shows the kind its name's words call it, wherever the ledger names it`() throws {
        let context = LedgerWords.context
        let cases = try InspectorActorTests.subjects()
        #expect(cases.count { $0.kind != $0.subject.kind } == 4)
        for named in cases {
            #expect(named.subject.shownKind == named.kind, "\(named)")
            let day = try Ledgers.day(of: LedgerSummarySampledTests.addresses(1, by: named.subject))
            let users = try DestinationRow(Ledgers.only(day), context: context).users
            #expect(users.named.map(\.kind) == [named.kind], "\(named)")
            #expect(users.text.reading(.styled).text == named.actor, "\(named)")
            let program = try #require(LedgerByProgram(day).programs.first)
            let row = ProgramRow(program, of: day, context: context)
            #expect(row.kind == named.kind, "\(named)")
            #expect(row.name.reading(.styled).text == named.actor, "\(named)")
        }
    }
}
