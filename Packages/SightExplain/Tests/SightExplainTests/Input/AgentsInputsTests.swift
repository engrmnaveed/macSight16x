// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The Agents list's inputs (M2-12, A2a): each refuses what cannot be right, by a refusal of its own, and accepts the
/// copy guide's sample day.
struct AgentsInputsTests {
    @Test func `a run is an agent's or a bot's session, of the person's account`() throws {
        _ = try Agents.run(Subjects.registered("Claude Code"))
        _ = try Agents.run(Agents.observed("OpenClaw", kind: .bot))
        for kind: Subject.Kind in [.app, .system, .possibleAgent, .program, .notKnown] {
            let subject = try kind == .system ? Subjects.system() : kind == .notKnown
                ? Subjects.notKnown() : Subjects.observed("Zed", kind: kind)
            #expect(throws: AgentsInputRefusal.notAnAgentOrBot) { try Agents.run(subject) }
        }
        let noSession = try Subject(
            id: ActorID(),
            session: nil,
            kind: .agent,
            name: .observed(ObservedString("Zed")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil)
        )
        #expect(throws: AgentsInputRefusal.subjectHasNoSession) { try Agents.run(noSession) }
        let another = try Subject(
            id: ActorID(),
            session: SessionID(),
            kind: .agent,
            name: .observed(ObservedString("Zed")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: .known(true)),
            account: .another
        )
        #expect(throws: AgentsInputRefusal.anotherAccount) { try Agents.run(another) }
    }

    /// A time active today, for an idle run.
    static func idle(_ active: Observed<Duration>, _ coverage: Coverage = .exact) throws -> AgentRun.Activity {
        try .idle(since: SampleTime.at(9, 40), activeToday: Figure(active, coverage: coverage))
    }

    @Test func `a run's time active today is never below zero`() throws {
        let codex = try Subjects.registered("Codex")
        #expect(throws: AgentsInputRefusal.negativeDuration) {
            try Agents.run(codex, activity: Self.idle(.known(.seconds(-1))))
        }
        _ = try Agents.run(codex, activity: Self.idle(.known(.zero)))
        _ = try Agents.run(codex, activity: Self.idle(.unknown(.notCovered), .unavailable))
    }

    /// The lead's ruling F6 on the review: no run is active today for longer than a day, or for longer than it had run
    /// when its quiet began.
    @Test func `a run's time active today is no longer than a day, nor than it had run`() throws {
        let codex = try Subjects.registered("Codex")
        let tooLong: [(AgentRun.Start, Observed<Duration>)] = [
            (.seenSince(SampleTime.at(-30, 0)), .known(.seconds(24 * 3600 + 1))),
            (.began(SampleTime.at(9, 12)), .known(.seconds(29 * 60))),
        ]
        for (start, active) in tooLong {
            #expect(throws: AgentsInputRefusal.activeLongerThanPossible) {
                try Agents.run(codex, start: start, activity: Self.idle(active))
            }
        }
        // Exactly as long as it had run is right, and a run seen only after it began may have run any time before.
        _ = try Agents.run(codex, start: .began(SampleTime.at(9, 12)), activity: Self.idle(.known(.seconds(28 * 60))))
        _ = try Agents.run(codex, start: .seenSince(SampleTime.at(9, 12)), activity: Self.idle(.known(.seconds(3600))))
        // A lower bound is still a time it was active.
        let lowerBound = try Self.idle(.known(.seconds(3600)), .sampled)
        #expect(throws: AgentsInputRefusal.activeLongerThanPossible) {
            try Agents.run(codex, start: .began(SampleTime.at(9, 12)), activity: lowerBound)
        }
    }

    /// An idle run's quiet is counted from its last activity at the earliest (`IdleRule`), so activity after it began
    /// cannot be right.
    @Test func `an idle run was not active after its quiet began`() throws {
        let codex = try Subjects.registered("Codex")
        let idle = try Self.idle(.unknown(.notReported))
        #expect(throws: AgentsInputRefusal.lastActiveAfterIdle) {
            try Agents.run(codex, activity: idle, lastActive: .known(SampleTime.at(9, 41)))
        }
        _ = try Agents.run(codex, activity: idle, lastActive: .known(SampleTime.at(9, 40)))
        _ = try Agents.run(codex, activity: idle, lastActive: .known(SampleTime.at(9, 30)))
        // A run that is working may have been active at any time.
        _ = try Agents.run(codex, activity: .working, lastActive: .known(SampleTime.at(9, 41)))
    }

    @Test func `the widest reach of a run's listeners is told, and none from no listener`() throws {
        let bot = try Agents.observed("OpenClaw", kind: .bot)
        func reach(_ reaches: [Observed<Exposure.Reach>]) -> AgentRun.Reach {
            AgentRun.Reach(widestOf: reaches.map { Exposure(subject: bot, reach: $0, port: .known(8787)) })
        }
        #expect(reach([]) == .none)
        #expect(reach([.known(.thisMacOnly)]) == .thisMacOnly)
        #expect(reach([.known(.thisMacOnly), .unknown(.notReported)]) == .notKnown)
        #expect(reach([.unknown(.notReported), .known(.anyDeviceOnYourNetwork)]) == .anyDeviceOnYourNetwork)
        #expect(reach([.known(.anyDeviceOnYourNetwork), .known(.thisMacOnly)]) == .anyDeviceOnYourNetwork)
    }

    @Test func `totals refuse a count below zero and more new services than services, both exact`() throws {
        #expect(throws: AgentsInputRefusal.negativeCount) {
            try ServiceTotals(services: Agents.exact(-1), newServices: Agents.exact(0), sent: Agents.exact(0))
        }
        #expect(throws: AgentsInputRefusal.negativeCount) {
            try ServiceTotals(services: Agents.exact(2), newServices: Agents.exact(-2), sent: Agents.exact(0))
        }
        #expect(throws: AgentsInputRefusal.moreNewServicesThanServices) {
            try ServiceTotals(services: Agents.exact(2), newServices: Agents.exact(3), sent: Agents.exact(0))
        }
        // A lower bound may be either side of the other.
        _ = try ServiceTotals(
            services: Figure(.known(2), coverage: .sampled),
            newServices: Agents.exact(3),
            sent: Agents.exact(0)
        )
        _ = try Agents.totals(14, new: 2, sent: 3_400_000)
    }

    @Test func `the apps' figures refuse a count below zero and more online now than today, both exact`() throws {
        let totals = try Agents.totals(9, sent: 5_200_000)
        #expect(throws: AgentsInputRefusal.negativeCount) {
            try AppsSummary(apps: Agents.exact(-1), onlineNow: Agents.exact(0), totals: totals)
        }
        #expect(throws: AgentsInputRefusal.negativeCount) {
            try AppsSummary(apps: Agents.exact(1), onlineNow: Agents.exact(-1), totals: totals)
        }
        #expect(throws: AgentsInputRefusal.moreOnlineThanApps) {
            try AppsSummary(apps: Agents.exact(5), onlineNow: Agents.exact(6), totals: totals)
        }
        _ = try AppsSummary(apps: Agents.exact(12), onlineNow: Agents.exact(5), totals: totals)
        _ = try AppsSummary(apps: Figure(.known(5), coverage: .sampled), onlineNow: Agents.exact(6), totals: totals)
    }

    @Test func `a possible agent's evidence is of a possible agent of the person's account`() throws {
        func evidence(_ program: Subject) throws -> PossibleAgentEvidence {
            try PossibleAgentEvidence(
                program: program,
                running: .known(true),
                provider: Agents.anthropic(),
                tools: [ObservedString("git")],
                moreTools: 0,
                knownBy: .signature
            )
        }
        _ = try evidence(Agents.possible("aider"))
        #expect(throws: AgentsInputRefusal.notAPossibleAgent) {
            try evidence(Subjects.observed("aider", kind: .program))
        }
        #expect(throws: AgentsInputRefusal.notAPossibleAgent) { try evidence(Agents.observed("aider")) }
        #expect(throws: AgentsInputRefusal.anotherAccount) {
            try evidence(Agents.possible("aider", account: .another))
        }
    }

    @Test func `a possible agent ran at least one tool, and a tool given twice is kept once`() throws {
        #expect(throws: AgentsInputRefusal.noToolRun) { try Agents.aider(tools: []) }
        #expect(throws: AgentsInputRefusal.negativeCount) { try Agents.aider(moreTools: -1) }
        // Tools it ran with no name to give: they are counted, so there is something it ran.
        #expect(try Agents.aider(tools: [], moreTools: 1).toolCount == 1)
        #expect(try Agents.aider(moreTools: 3).toolCount == 5)
        let twice = try Agents.aider(tools: ["git", "pytest", "git", "pytest", "zsh"])
        #expect(twice.tools == ["git", "pytest", "zsh"].map(ObservedString.init))
        // Names that only look alike are different programs.
        let alike = try Agents.aider(tools: ["git", "git\u{200B}"])
        #expect(alike.tools.count == 2)
    }

    /// The lead's ruling F2 on the review: a provider is accepted only where the evidence is the address's own or a
    /// name tied to it, in the model providers' category. A name the program only claimed is refused, whatever it
    /// claims: the rule for possible agents never reads one (M2-27).
    @Test func `the provider is a recognized model provider, never an address with a claimed name`() throws {
        _ = try Agents.aider(provider: Agents.anthropic())
        let notAProvider: [Destination] = try [
            Destinations.github(),
            DestinationTests.service("x", "X", host: nil, category: "analytics"),
            Places.host("api.model.example"),
            Places.address(.ipv4(192, 0, 2, 7)),
            Places.thisMac(11434),
            Agents.claimedProvider(),
            Places.address(.ipv4(192, 0, 2, 8), claim: "github.com"),
            Places.host("api.model.example", claim: "api.anthropic.com"),
        ]
        for destination in notAProvider {
            #expect(throws: AgentsInputRefusal.notAModelProvider) { try Agents.aider(provider: destination) }
        }
    }

    @Test func `the inputs print as placeholders, never their names`() throws {
        let run = try Agents.run(Agents.observed("do-not-print"))
        let evidence = try Agents.aider(name: "do-not-print")
        for value in [run as Any, evidence as Any] {
            var dumped = ""
            dump(value, to: &dumped)
            #expect(!"\(value)".contains("do-not-print"))
            #expect(!dumped.contains("do-not-print"))
        }
    }

    @Test func `equal inputs hash alike`() throws {
        let subject = try Subjects.registered("Claude Code")
        let one = try Agents.run(subject)
        let same = try Agents.run(subject)
        #expect(one == same && one.hashValue == same.hashValue)
        #expect(try one != Agents.run(subject, activity: .notCovered))
        let totals = try Agents.totals(14, new: 2, sent: 3_400_000)
        #expect(try totals.hashValue == Agents.totals(14, new: 2, sent: 3_400_000).hashValue)
        let program = try Agents.possible("aider")
        func evidence(more: Int = 0, _ knownBy: PossibleAgentProposal.KnownBy = .signature) throws
            -> PossibleAgentEvidence
        {
            try PossibleAgentEvidence(
                program: program,
                running: .known(true),
                provider: Agents.anthropic(),
                tools: [ObservedString("git")],
                moreTools: more,
                knownBy: knownBy
            )
        }
        #expect(try evidence() == evidence() && evidence().hashValue == evidence().hashValue)
        #expect(try evidence() != evidence(more: 1))
        #expect(try evidence() != evidence(.sharedInterpreter))
    }
}
