// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The inspector over another account's connection (`decisions.md` #62 a): like its line of the timeline
/// (`BurstGrouperOtherAccountTests`), it says nothing of a decision, whatever the record holds, and has no Held for.
struct InspectorOtherAccountTests {
    typealias Rules = BurstGrouperOtherAccountTests

    /// Everything the inspector says of a connection with a decision, its labels and its explanations with it.
    static func said(_ decided: Rules.Decided, subject: Subject, ended: Bool) throws -> [String] {
        let destination = try Places.address(.ipv4(192, 0, 2, 17))
        let connection = try ConnectionActivityTests.activity(
            subject: subject,
            destination: destination,
            bytes: .known(ByteCounts(sent: 1000, received: 2000)),
            firstSeen: Inspections.heldFrom,
            lastSeen: ended ? Inspections.heldUntil : Inspections.heldFrom,
            end: ended ? ConnectionEnd(time: Inspections.heldUntil, isExact: true) : nil,
            verdict: decided.verdict,
            reason: decided.reason,
            hold: decided.hold,
            remote: Flow.remote(of: destination)
        )
        let span = try decided.hold.map { hold in
            try ConnectionInspection.HoldSpan(
                start: .known(Inspections.heldFrom),
                end: hold.outcome == .waiting ? nil : .known(Inspections.heldUntil)
            )
        }
        let content = try Inspections.content(Inspections.make(connection, hold: span))
        let explained = content.all.compactMap(\.help).flatMap { [$0.question, $0.answer] }
        return [content.everything, content.path.verdict.text] + content.all.map(\.label) + explained
    }

    @Test(arguments: [true, false])
    func `the inspector never says another account's connection was allowed, held or stopped`(_ ended: Bool) throws {
        let other = try Rules.other()
        for decided in Rules.Decided.all {
            let said = try Self.said(decided, subject: other, ended: ended)
            #expect(said.contains("Seen only"))
            for word in Rules.decisionWords {
                #expect(!said.contains { $0.lowercased().contains(word) }, "\(decided.verdict): \(word)")
            }
        }
    }

    /// The same connections of the person's own are told with those words, so the check above can fail.
    @Test func `the inspector says what was decided for the person's own`() throws {
        let person = try Subjects.observed("helperd", kind: .program)
        var untold = Set(Rules.decisionWords)
        var labels: Set<String> = []
        for decided in Rules.Decided.all {
            let said = try Self.said(decided, subject: person, ended: false)
            #expect(!said.contains("Seen only"))
            untold = untold.filter { word in !said.contains { $0.lowercased().contains(word) } }
            labels.formUnion(said)
        }
        #expect(untold.isEmpty, "never said: \(untold.sorted())")
        #expect(labels.contains("Held for"))
    }

    /// What the inspector's First seen says of a connection with a first contact, and with the dates a source holds
    /// that can stand beside it.
    static func firstSeen(_ contact: ConnectionActivity.FirstContact, subject: Subject) throws -> [String] {
        let connection = try ConnectionActivityTests.activity(
            subject: subject,
            destination: Places.address(.ipv4(192, 0, 2, 17)),
            firstSeen: Inspections.heldFrom,
            lastSeen: Inspections.heldUntil,
            firstContact: contact
        )
        // A first contact's date is the connection's own, and the actor's is never before the Mac's.
        let isMacs = contact.forMac == .known(true)
        let isActors = isMacs || contact.forActor == .known(true)
        let dates = ConnectionInspection.FirstSightings(
            forActor: .known(isActors ? Inspections.heldFrom : SampleTime.at(8, 5)),
            forMac: .known(isMacs ? Inspections.heldFrom : SampleTime.at(-24, 0))
        )
        return try [dates, .init(forActor: .unknown(.notReported), forMac: .unknown(.notReported))].flatMap {
            try Inspections.content(Inspections.make(connection, firstSightings: $0)).lines(.firstSeen)
        }
    }

    /// No "New", no "Seen before", no day and no time, even where a source holds one; the person's own has them.
    @Test func `the inspector says nothing of a first contact for another account's`() throws {
        let other = try Rules.other()
        let person = try Subjects.observed("helperd", kind: .program)
        var persons: Set<String> = []
        for contact in Rules.firstContacts {
            #expect(try Self.firstSeen(contact, subject: other) == ["Not known", "Not known"])
            try persons.formUnion(Self.firstSeen(contact, subject: person))
        }
        for word in ["New", "Seen before", "08:05:00", "Yesterday"] {
            #expect(persons.contains { $0.contains(word) }, "\(word)")
        }
    }
}
