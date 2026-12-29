// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightExplain
import SightNet
import Testing

// What the Agents list's tests build from: the copy guide's sample day (§8) at 10:02, as B6, C5 and F3 draw it. Claude
// Code, Codex and Cursor are the bundled registry's entries, since a subject is named by the entry its attribution
// matched (the lead's ruling F4 on the review); OpenClaw and aider are names as observed (ruling Q4 on M2-12). No team,
// signing identifier, path or registry key is written here (hard rule 8).

/// Agents and bots as the Agents list has them.
enum Agents {
    /// An agent or a bot named as observed, in a session whose root is running.
    static func observed(_ name: String, kind: Subject.Kind = .agent) throws -> Subject {
        try Subject(
            id: ActorID(),
            session: SessionID(),
            kind: kind,
            name: .observed(ObservedString(name)),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: .known(true))
        )
    }

    /// A possible agent, named by its program, with no session.
    static func possible(_ name: String, account: Subject.Account = .person) throws -> Subject {
        try Subject(
            id: ActorID(),
            session: nil,
            kind: .possibleAgent,
            name: .observed(ObservedString(name)),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil),
            account: account
        )
    }

    /// A run with the parts a test does not change filled in: a project, begun at 09:12, working.
    static func run(
        _ subject: Subject,
        project: AgentRun.Project = .named(ObservedString("acme-api"), parent: nil),
        host: AgentRun.Host = .notKnown,
        start: AgentRun.Start = .began(SampleTime.at(9, 12)),
        activity: AgentRun.Activity = .working,
        lastActive: Observed<Date> = .unknown(.notCovered),
        exposure: Observed<AgentRun.Reach> = .unknown(.notCovered)
    ) throws -> AgentRun {
        try AgentRun(
            subject: subject,
            project: project,
            host: host,
            start: start,
            activity: activity,
            lastActive: lastActive,
            exposure: exposure
        )
    }

    /// A figure known exactly.
    static func exact<Value>(_ value: Value) throws -> Figure<Value> {
        try Figure(.known(value), coverage: .exact)
    }

    /// A figure Sight counted only in part: a lower bound.
    static func atLeast<Value>(_ value: Value) throws -> Figure<Value> {
        try Figure(.known(value), coverage: .sampled)
    }

    /// A figure Sight does not know.
    static func notKnown<Value>(_: Value.Type) throws -> Figure<Value> {
        try Figure(.unknown(.notReported), coverage: .exact)
    }

    /// Totals with every figure known exactly.
    static func totals(_ services: Int, new: Int = 0, sent: UInt64) throws -> ServiceTotals {
        try ServiceTotals(services: exact(services), newServices: exact(new), sent: exact(sent))
    }

    /// Anthropic, as the knowledge base recognizes it from the address or a name tied to it.
    static func anthropic() throws -> Destination {
        try DestinationTests.service("anthropic", "Anthropic", host: "api.anthropic.com", category: "model-providers")
    }

    /// A model provider the program only claimed: an address, with the name it sent.
    static func claimedProvider() throws -> Destination {
        try Places.address(.ipv4(192, 0, 2, 7), claim: "api.anthropic.com")
    }

    /// aider's evidence, as C5 draws it: it runs, reached Anthropic, and ran git and pytest.
    static func aider(
        running: Observed<Bool> = .known(true),
        provider: Destination? = nil,
        tools: [String] = ["git", "pytest"],
        moreTools: Int = 0,
        name: String = "aider",
        knownBy: PossibleAgentProposal.KnownBy = .signature
    ) throws -> PossibleAgentEvidence {
        try PossibleAgentEvidence(
            program: possible(name),
            running: running,
            provider: provider ?? anthropic(),
            tools: tools.map(ObservedString.init),
            moreTools: moreTools,
            knownBy: knownBy
        )
    }
}

/// A source that has told of every connection and counted what each carries since long before the test's day began: the
/// one the tests about anything else read with.
extension AgentsReading {
    static let countedAllAlong = Observed<Date>.known(.distantPast)

    /// What the sources of its day can know: everything.
    static let knowsAll = AgentSessionReading.Connections.seen(Record.coverage(), areDecided: true)

    /// What they can know where connections are only looked at now and then: no name, no amount and no decision.
    static let knowsLooks = AgentSessionReading.Connections.seen(
        ProviderCapabilities.sampling.coverage, areDecided: ProviderCapabilities.sampling.canEnforce
    )
}

extension OngoingSession {
    /// The run, of a source that counted all along.
    func run(today: ActorsToday, at watermark: Watermark) throws(AgentsInputRefusal) -> AgentRun {
        try run(today: today, at: watermark, countedSince: AgentsReading.countedAllAlong)
    }
}

extension ListedRun {
    /// The rows, of a source that counted all along.
    static func listed(
        _ sessions: [OngoingSession],
        today: ActorsToday,
        at watermark: Watermark
    ) -> (rows: [ListedRun], refused: Int) {
        listed(sessions, today: today, at: watermark, countedSince: AgentsReading.countedAllAlong)
    }
}

extension ActorsToday {
    /// The day's inputs added up, on a day that began at `Clock.start` unless a test says otherwise, for a test that
    /// says nothing of how far the connections were read: at the day's own start, as `DestinationLedger.day` is, when
    /// no time of it has passed that could be unread (`CoveredTime.isBehind(readThrough:at:)`).
    init(_ inputs: some Sequence<BurstGrouper.Input>, dayStart: Date = Clock.start) {
        self.init(inputs, dayStart: dayStart, at: dayStart)
    }

    /// The day's inputs added up at a moment, for a test that says nothing of what the day's sources can know: they
    /// can know everything.
    init(
        _ inputs: some Sequence<BurstGrouper.Input>,
        dayStart: Date,
        at moment: Date,
        configuration: BurstGrouper.Configuration = .standard
    ) {
        self.init(
            inputs, dayStart: dayStart, connections: AgentsReading.knowsAll, at: moment, configuration: configuration
        )
    }
}

/// The design frames, read from this checkout, so that an expected string is checked against the frame it comes from.
enum Frames {
    static let folder = "docs/design/handoff/"

    /// A frame's text.
    static func text(_ name: String) throws -> String {
        try #require(String(bytes: Repository.bytes(folder + name), encoding: .utf8), "no frame \(name)")
    }

    /// Whether a frame draws `words` as the whole text of one element (`>words<`).
    static func draws(_ words: String, in name: String) throws -> Bool {
        try text(name).contains(">\(words)<")
    }
}

/// Numbers and times in a 24-hour format, as the frames and the copy guide's examples show them (§7): "03:10".
enum Formats24 {
    static let formatter = SightFormatter(
        locale: Locale(identifier: "en_GB"),
        calendar: Calendar(identifier: .gregorian),
        timeZone: .gmt
    )

    static let context = SentenceContext(reserved: Registry.reserved, suffixes: Suffixes.bundled, formatter: formatter)
}

/// The context the Agents list's sentences are tested in: the bundled registry's names reserved, so that Claude Code
/// and Codex, named by their entries, are never read as names that pass for one.
enum AgentsWords {
    static let reserved: ReservedNames = BundledRegistry.registry.map(ReservedNames.init(registry:)) ?? .withoutRegistry

    static let context = SentenceContext(reserved: reserved, suffixes: Suffixes.bundled, formatter: Formats.formatter)
}
