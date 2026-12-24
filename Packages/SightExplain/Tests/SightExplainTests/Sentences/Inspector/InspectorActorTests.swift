// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What the inspector calls the actor beside its name: the chip's kind, whose a first sighting is, and which process
/// may bear the actor's name. None of them says more than the name's own words do.
struct InspectorActorTests {
    struct Named: Sendable, CustomTestStringConvertible {
        let subject: Subject
        let kind: Subject.Kind
        let actor: String
        /// Whose the first sightings are said to be, after "for".
        let whose: String

        var testDescription: String {
            "\(actor), \(kind)"
        }
    }

    /// Every kind of subject, and those whose words call them less than their kind.
    static func subjects() throws -> [Named] {
        let agent = "Claude Code"
        return try [
            Named(subject: Subjects.registered(agent), kind: .agent, actor: agent, whose: "this agent"),
            Named(subject: Subjects.bot("Example Bot"), kind: .bot, actor: "Example Bot", whose: "this bot"),
            Named(subject: Subjects.observed("Example App"), kind: .app, actor: "Example App", whose: "this app"),
            Named(
                subject: Subjects.observed("tool", kind: .possibleAgent), kind: .possibleAgent,
                actor: "tool", whose: "this program"
            ),
            Named(
                subject: Subjects.observed("tool", kind: .program), kind: .program,
                actor: "tool", whose: "this program"
            ),
            Named(
                subject: Subjects.notKnown(), kind: .notKnown,
                actor: "A program Sight couldn't identify", whose: "this program"
            ),
            Named(subject: Subjects.system(), kind: .system, actor: "macOS", whose: "macOS"),
            // The words only say that it looks like part of macOS, so nothing beside them says that it is. The first
            // strength is what the resolver gives on a day of 1.0, where no process is seen to answer for itself.
            Named(
                subject: Subjects.system(strength: .incomplete), kind: .program,
                actor: "Software that looks like part of macOS", whose: "this program"
            ),
            Named(
                subject: Subjects.system(strength: .remembered), kind: .program,
                actor: "Software that looks like part of macOS", whose: "this program"
            ),
            // The words say a program did it, not the agent; what was seen before is still the agent's, by its name.
            Named(
                subject: Subjects.registered(agent, rootRunning: .known(false)), kind: .program,
                actor: "A program left over from Claude Code's session", whose: agent
            ),
            Named(
                subject: Subjects.registered(agent, rootRunning: .unknown(.notReported)), kind: .program,
                actor: "A program from Claude Code's session", whose: agent
            ),
        ]
    }

    /// "This agent" beside a chip that says Program would point at nothing on the panel, so the agent is named, with a
    /// span of its own as every name has. Both forms are proposals, listed in views.md §15.7.
    @Test func `an agent whose program made the connection is named beside its first sightings`() throws {
        let subject = try Subjects.registered("Claude Code", rootRunning: .known(false))
        let connection = try Inspections.connection(
            Places.host("files.drop.example"),
            subject: subject,
            firstContact: ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(false))
        )
        let content = try Inspections.content(connection)
        #expect(content.actorKind == .program)
        #expect(try content.lines(.firstSeen) == [
            "New today, 09:40:07 / for Claude Code", "Seen before / for this Mac",
        ])
        let note = try #require(content.field(.firstSeen).lines.first?.note)
        #expect(note.reading(.styled).names.map(\.slot) == [.agent])
        for words in ["for Claude Code", "for Claude Code and for this Mac"] {
            #expect(try InspectorWordsSourceTests.section().contains("\u{201C}\(words)\u{201D}"), "\(words)")
        }
    }

    @Test func `the kind beside an actor's name and whose its first sightings are say no more than its words`() throws {
        let cases = try Self.subjects()
        #expect(Set(cases.map(\.subject.kind)).count == 7)
        for named in cases {
            let connection = try Inspections.connection(
                Places.host("files.drop.example"),
                subject: named.subject,
                firstContact: ConnectionActivity.FirstContact(forActor: .known(false), forMac: .known(false))
            )
            let content = try Inspections.content(connection)
            #expect(try content.lines(.actor) == [named.actor])
            #expect(content.actorKind == named.kind, "\(named)")
            #expect(try content.lines(.firstSeen) == ["Seen before / for \(named.whose) and for this Mac"], "\(named)")
        }
    }

    // MARK: Which process is the actor's own

    /// The process's title in the path, for a connection of Claude Code's made by a process that has its name.
    static func title(tool: ConnectionActivity.Tool) throws -> String? {
        let connection = try ConnectionActivityTests.activity(
            subject: Subjects.registered("Claude Code"),
            tool: tool,
            destination: Places.host("api.code.example")
        )
        let chain = try Processes.alone(name: "Claude Code")
        let inspection = try Inspections.make(connection, processes: .known(chain))
        return try Inspections.content(inspection).path.process?.title.reading(.styled).text
    }

    /// The process that made a connection the subject's own program made is the subject's, though the process the
    /// agent was recognized by is not known. One the agent only ran may have taken its name, and so may one that is
    /// not known to be either.
    @Test func `the process of a connection the actor's own program made bears the actor's name as it is`() throws {
        #expect(try Self.title(tool: .subjectItself) == "Claude Code")
        #expect(try Self.title(tool: .notKnown(.notReported)) == "A program named Claude Code")
        let named = ConnectionActivity.Tool.named(ObservedString("Claude Code"))
        #expect(try Self.title(tool: named) == "A program named Claude Code")
    }

    /// Only the process that made it: one above that has the same name is not the subject's own program for that.
    @Test func `a process above a connection the actor's own program made is not the actor's for that`() throws {
        let connection = try ConnectionActivityTests.activity(
            subject: Subjects.registered("Claude Code"),
            tool: .subjectItself,
            destination: Places.host("api.code.example")
        )
        let chain = try Processes.chain(in: [
            Processes.record(Processes.curl, parent: .known(Processes.terminal), name: "Claude Code"),
            Processes.record(Processes.terminal, parent: .known(Processes.launchd), name: "Claude Code"),
        ])
        let content = try Inspections.content(Inspections.make(connection, processes: .known(chain)))
        #expect(content.path.process?.title.reading(.styled).text == "Claude Code")
        #expect(try content.lines(.parentChain) == ["← a program named Claude Code 611"])
    }
}
