// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// A connection whose destination is not kept, as a browser's own is recorded (`../decisions.md` #98): the inspector
/// shows who made it, when and how much, and says of where it went that it is not kept, as a row of the timeline does,
/// never that it is not known.
struct InspectorNotKeptTests {
    @Test func `where it went reads Not kept, in the path and in every field of Where`() throws {
        let content = try Inspections.content(Inspections.notKept(), processes: .known(Processes.alone()))
        #expect(content.fields.place.map(\.id) == [.host, .addressAndPort, .firstSeen])
        for id in [InspectorField.Fact.host, .addressAndPort, .firstSeen] {
            let field = try content.field(id)
            #expect(try content.lines(id) == ["Not kept"])
            #expect(field.lines.map(\.isKnown) == [false])
        }
        #expect(content.path.host.title.text == "Not kept")
        #expect(content.path.address.title.text == "Not kept")
        #expect(!content.path.host.isKnown && !content.path.address.isKnown)
        #expect(!content.isUnrecognized, "it was not looked up, so it is not one Sight does not recognize")
    }

    @Test func `its times, its counts and who made it are shown as for any other`() throws {
        let content = try Inspections.content(Inspections.notKept(), processes: .known(Processes.alone()))
        let other = try Inspections.content(
            Inspections.connection(Places.host("files.drop.example")),
            processes: .known(Processes.alone())
        )
        #expect(content.fields.who == other.fields.who)
        #expect(content.fields.amount == other.fields.amount)
        #expect(content.actorKind == other.actorKind)
        #expect(content.path.process == other.path.process)
        #expect(content.path.verdict == other.path.verdict)
        #expect(try content.lines(.sent) == ["1.0 KB"])
        #expect(content.summary.reading(.plain).text == "“Example App” sent 1.0 KB and received 2.0 KB.")
    }

    @Test func `a held one says what Sight did, and still not where`() throws {
        let hold = HoldFacts(id: HoldID(), attempted: .known(1_200_000), outcome: .keptStoppedByYou)
        let connection = try Inspections.notKept(bytes: .known(ByteCounts(sent: 0, received: 0)), hold: hold)
        let span = try ConnectionInspection.HoldSpan(
            start: .known(Inspections.heldFrom), end: .known(Inspections.heldUntil)
        )
        let content = try Inspections.content(Inspections.make(connection, hold: span))
        #expect(content.path.verdict == .stoppedByYou)
        #expect(try content.lines(.heldFor) == ["24 seconds"])
        #expect(try content.lines(.host) == ["Not kept"])
        #expect(!content.everything.contains("an address"))
    }

    /// `../decisions.md` #62 a and #98 together: whose it is and how much. Its address is not shown, so the summary
    /// does not say that it is.
    @Test func `another account's reads Not kept too, and nothing says that its address is shown`() throws {
        let subject = try ConnectionInspectionTests.anotherAccounts().subject
        let content = try Inspections.content(Inspections.notKept(subject: subject))
        #expect(!content.everything.contains("private"))
        #expect(try content.lines(.host) == ["Not kept"])
        #expect(content.path.nodes.map(\.title.text) == ["Another account on this Mac", "Not kept", "Not kept"])
        #expect(content.summary.text
            == "This connection belongs to another account on this Mac. Sight shows only how much it carried.")
    }
}
