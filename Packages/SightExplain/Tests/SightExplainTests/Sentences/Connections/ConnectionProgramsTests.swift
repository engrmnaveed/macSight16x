// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import Testing

/// The programs a closed hour of the timeline names (`ConnectionTimeline.programs`): those of its lines, each once,
/// the agents first, and how many more there are.
struct ConnectionProgramsTests {
    static func read(_ subjects: [Subject], _ kind: SentenceReading.Kind = .styled) -> String? {
        ConnectionTimeline.programs(of: subjects, context: Words.context)?.reading(kind).text
    }

    @Test func `up to four programs are all named, and of more the first three`() throws {
        let agents = try ["Codex", "Claude Code"].map { try Subjects.registered($0) }
        let apps = try ["Slack", "Mail", "atlas", "Xcode"].map { try Subjects.observed($0) }
        #expect(Self.read([]) == nil)
        #expect(Self.read([apps[0]]) == "Slack")
        #expect(Self.read(apps.prefix(2) + []) == "Mail and Slack")
        #expect(Self.read([apps[0]] + agents) == "Claude Code, Codex, and Slack")
        #expect(Self.read(apps.prefix(2) + agents) == "Claude Code, Codex, Mail, and Slack")
        #expect(Self.read(apps.prefix(3) + agents) == "Claude Code, Codex, atlas, and 2 more")
        #expect(Self.read(apps + agents) == "Claude Code, Codex, atlas, and 3 more")
    }

    /// An agent, a bot and one that may be an agent come first, then the others by name, then what has no name of its
    /// own, whatever order the lines come in.
    @Test func `the agents come first, and what a line can only describe last`() throws {
        let agent = try Subjects.registered("Codex")
        let left = try Subject(
            id: agent.id, session: agent.session, kind: agent.kind, name: agent.name,
            basis: Subject.Basis(strength: .observed, rule: .codeSignature, sessionRootRunning: .known(false))
        )
        let subjects = try [
            Subjects.notKnown(), Subjects.system(), left, Subjects.observed("Mail"),
            Subjects.observed("helper", kind: .possibleAgent), Subjects.bot("Nightly"), agent,
        ]
        var random = SplitMix(seed: 7)
        for _ in 0 ..< 10 {
            #expect(Self.read(subjects.shuffled(using: &random)) == "Codex, Nightly, helper, and 4 more")
        }
        #expect(Self.read(Array(subjects.prefix(4)))
            == "macOS, Mail, a program left over from Codex's session, and a program Sight couldn't identify")
        #expect(Self.read([subjects[0]]) == "A program Sight couldn't identify")
    }

    /// Two lines of one program name it once: its sessions, its tools and how sure Sight is of a process part nothing
    /// a header says.
    @Test func `a program is named once however many lines it has`() throws {
        let agent = try Subjects.registered("Claude Code")
        let session = try Subject(
            id: agent.id, session: SessionID(), kind: agent.kind, name: agent.name, basis: agent.basis
        )
        let mail = try Subjects.observed("Mail")
        #expect(Self.read([
            agent, session, agent, mail, mail.with(strength: .remembered, sessionRootRunning: nil),
        ]) == "Claude Code and Mail")
    }

    /// Another account's programs are never named without saying whose they are, which a list of names has no room for:
    /// they are among those that are only counted.
    @Test func `another account's programs are counted, not named`() throws {
        let subjects = try ["Claude Code", "Mail", "Slack", "Xcode"].map { try Subjects.observed($0) }
        let other = try Subject(
            id: ActorID(), session: nil, kind: .program, name: .observed(ObservedString("sync-helper")),
            basis: subjects[1].basis, account: .another
        )
        #expect(Self.read([other]) == nil)
        #expect(Self.read([other, subjects[1]]) == "Mail and 1 more")
        #expect(Self.read([other] + subjects[1 ... 2]) == "Mail, Slack, and 1 more")
        #expect(Self.read([other] + subjects[1 ... 3]) == "Mail, Slack, Xcode, and 1 more")
    }

    /// A name can hold the list's own words. In the styled reading it has a range, which a view draws in a style of its
    /// own, and in the plain one it is in quotation marks; one that passes for another's is marked in both.
    @Test func `a name that reads as a list is told from the list`() throws {
        let subjects = try ["Codex, Mail, and 25 more", "macOS"].map { try Subjects.observed($0) }
        let programs = try #require(ConnectionTimeline.programs(of: subjects, context: Words.context))
        let styled = programs.reading(.styled)
        #expect(styled.names.count == 2)
        #expect(programs.text.contains("\u{201C}Codex, Mail, and 25 more\u{201D}"))
        #expect(programs.text.hasPrefix("A program named ") && programs.text.contains("macOS"))
    }

    /// A name of two words is in quotation marks where it is read out, and stands where its letters do all the same.
    @Test func `the names are in the order of their letters, whatever is around them`() throws {
        let subjects = try ["Slack", "Zed Bob", "Final Draft", "atlas"].map { try Subjects.observed($0) }
        #expect(Self.read(subjects) == "atlas, Final Draft, Slack, and Zed Bob")
        #expect(Self.read(subjects, .plain)
            == "atlas, \u{201C}Final Draft\u{201D}, Slack, and \u{201C}Zed Bob\u{201D}")
    }
}
