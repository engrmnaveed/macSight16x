// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import Testing

// What the input tests build values from. The sample day is the copy guide's (§8): Wednesday, with 10:02 as "now". An
// actor is given by name and kind only, as the guide has it, and no team, signing identifier, path or registry key is
// written here (hard rule 8): the entries for Claude Code, Cursor and Codex are read from the bundled registry by their
// names, and every other actor is a name as observed.

/// A clock time on the sample day.
enum SampleTime {
    /// Midnight of Wednesday 9 December 2026 (UTC), the day the guide's sample hold falls on.
    static let midnight = Date(timeIntervalSince1970: 1_796_774_400)

    static func at(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        midnight.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60 + second))
    }

    static let now = at(10, 2)
}

/// The entries of the bundled registry the sample day names.
enum BundledRegistry {
    static let registry: AgentRegistry? = try? AgentRegistry(decoding: Repository
        .bytes("Resources/Registry/agents.json"))

    /// The entry of the agent with this name.
    static func entry(named name: String) throws -> RegistryEntry {
        let registry = try #require(registry, "the bundled registry was refused")
        return try #require(registry.entries.first { $0.name.untrusted == name }, "no entry named \(name)")
    }
}

/// Subjects as the sample day has them.
enum Subjects {
    /// An agent the registry names, in a session whose root is running, recognized by its signature.
    static func registered(
        _ name: String,
        kind: Subject.Kind = .agent,
        rule: MatchRule = .codeSignature,
        rootRunning: Observed<Bool> = .known(true)
    ) throws -> Subject {
        try Subject(
            id: ActorID(),
            session: SessionID(),
            kind: kind,
            name: .registered(BundledRegistry.entry(named: name)),
            basis: Subject.Basis(strength: .observed, rule: rule, sessionRootRunning: rootRunning)
        )
    }

    /// A subject with no session that is named as observed: an app, a program or a possible agent.
    static func observed(
        _ name: String,
        kind: Subject.Kind = .app,
        strength: AttributionStrength = .observed
    ) throws -> Subject {
        try Subject(
            id: ActorID(),
            session: nil,
            kind: kind,
            name: .observed(ObservedString(name)),
            basis: Subject.Basis(strength: strength, rule: nil, sessionRootRunning: nil)
        )
    }

    /// A bot named as observed, in a session whose root is running.
    static func bot(_ name: String) throws -> Subject {
        try Subject(
            id: ActorID(),
            session: SessionID(),
            kind: .bot,
            name: .observed(ObservedString(name)),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: .known(true))
        )
    }

    /// macOS: no name of its own, and no session.
    static func system(strength: AttributionStrength = .observed) throws -> Subject {
        try Subject(
            id: ActorID(),
            session: nil,
            kind: .system,
            name: .unnamed,
            basis: Subject.Basis(strength: strength, rule: nil, sessionRootRunning: nil)
        )
    }

    /// Nothing is known about the process behind it.
    static func notKnown() throws -> Subject {
        try Subject(
            id: ActorID(),
            session: nil,
            kind: .notKnown,
            name: .unnamed,
            basis: Subject.Basis(strength: .none, rule: nil, sessionRootRunning: nil)
        )
    }
}

extension SessionStart {
    /// The start of a session that a source saw begin.
    init(subject: Subject, project: Observed<ObservedString>, start: Date) throws(InputRefusal) {
        try self.init(subject: subject, project: project, start: start, isToTheSecond: true)
    }
}
