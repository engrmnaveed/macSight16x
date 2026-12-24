// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

extension NameRulePropertyTests {
    /// Every sentence a name stands in for its slot, at every depth.
    static func sentences(_ name: String, _ slot: Slot) throws -> [Sentence] {
        let bursts: [Burst] = switch slot {
        case .actor: try actorBursts(Subjects.observed(name)) + otherAccountBursts(Subjects.observed(name))
        case .agent:
            try agentBursts(name)
                + otherAccountBursts(Subjects.agent(name, rootRunning: .known(false)), tools: ["curl"])
        case .tool: try toolBursts(name) + otherAccountBursts(Subjects.bot("OpenClaw"), tools: [name])
        case .owner: try ownerBursts(Subjects.observed(name))
        }
        let watermark = SampleTime.watermark(SampleTime.now)
        var sentences = bursts.flatMap { burst in
            Depth.allCases.compactMap { depth in
                Sentence.connection(burst, at: watermark, depth: depth, context: Words.context)
            }
        }
        if slot == .actor {
            let actor = Names.observed(name)
            sentences.append(Sentence.ongoing(actor: actor, destination: Names.anthropic, depth: .glance))
            sentences.append(
                Sentence.sessionStart(agent: actor, project: .known(Names.observed("acme-api")), depth: .glance)
            )
            if let status = Sentence.stoppedStatus(count: 2, actor: actor, formatter: Formats.formatter) {
                sentences.append(status)
            }
        }
        return try sentences + eventSentences(name, slot)
    }

    /// The sentences that are not a connection's (pull request E), where the slot stands in them: the actor of the
    /// read, the exposure, each permission pattern, the session start and the summary from their inputs; the agent of a
    /// read and of an inherited access by a program left over from its session; and the app beside "through" in an
    /// inherited access.
    static func eventSentences(_ name: String, _ slot: Slot) throws -> [Sentence] {
        let context = Words.context
        switch slot {
        case .actor:
            let bot = try Subjects.bot(name)
            let start = try SessionStart(
                subject: bot,
                project: .known(ObservedString("acme-api")),
                start: SampleTime.now
            )
            let summaries = try SessionSummary.Period.allCases.map { period in
                try SessionSummary(
                    subject: bot,
                    services: Figure(.known(14), coverage: .exact),
                    newServices: Figure(.known(2), coverage: .exact),
                    sent: Figure(.known(3_400_000), coverage: .exact),
                    received: Figure(.unknown(.notReported), coverage: .exact),
                    commands: Figure(.known(212), coverage: .exact),
                    period: period
                )
            }
            return try EventNameRuleTests.sentences(actor: Subjects.observed(name))
                + ConnectionVerb.allCases.map { verb in
                    Sentence.sessionStart(start, verb: verb, depth: .glance, context: context)
                }
                + summaries.compactMap { Sentence.sessionSummary($0, depth: .glance, context: context) }
        case .agent:
            let left = try Subjects.agent(name, rootRunning: .known(false))
            let inherited = try PermissionEvent(
                subject: left,
                permission: .fullDiskAccess,
                happening: .inherited(through: Subjects.observed("Terminal"))
            )
            return [
                Sentence.sensitiveRead(
                    SensitiveRead(subject: left, thing: .awsCredentials, time: SampleTime.now),
                    depth: .glance,
                    context: context
                ),
                Sentence.permission(inherited, depth: .glance, context: context),
            ]
        case .tool:
            let inherited = try PermissionEvent(
                subject: Subjects.registered("Claude Code"),
                permission: .fullDiskAccess,
                happening: .inherited(through: Subjects.observed(name))
            )
            return Depth.allCases.map { Sentence.permission(inherited, depth: $0, context: context) }
        case .owner:
            return []
        }
    }

    static let unknown = Observed<ByteCounts>.unknown(.notReported)

    /// The actor in every form: talked to, new, an amount each way, a download, talking, nothing sent, three holds, a
    /// stop, and the neutral words.
    static func actorBursts(_ subject: Subject) throws -> [Burst] {
        let github = try Destinations.github()
        let drop = try Destinations.drop()
        return try [
            Bursts.make(subject: subject, destination: github, bytes: unknown),
            Bursts.make(subject: subject, destination: github, bytes: unknown, firstContact: .known(true)),
            Bursts.make(subject: subject, destination: github),
            Bursts.make(subject: subject, destination: github, bytes: .known(ByteCounts(sent: 10, received: 9000))),
            Bursts.make(
                subject: subject,
                destination: Destinations.npm(),
                bytes: .known(ByteCounts(sent: 1, received: 900))
            ),
            Bursts.make(subject: subject, destination: github, bytes: unknown, open: 1, talking: .whileOpen),
            Bursts.make(
                subject: subject,
                destination: github,
                connections: 3,
                bytes: .known(ByteCounts(sent: 0, received: 0))
            ),
            Bursts.make(subject: subject, destination: drop, line: Bursts.hold(.keptStoppedByYou)),
            Bursts.make(subject: subject, destination: drop, line: Bursts.hold(.waiting), unsealed: true),
            Bursts.make(subject: subject, destination: drop, line: Bursts.hold(.allowedOnce)),
            Bursts.make(subject: subject, destination: github, line: .stopped(reason: .lockdown)),
            Bursts.make(subject: subject, destination: github, bytes: unknown, notOutbound: 1),
            Bursts.make(subject: subject, destination: github, notOutbound: 1),
            Bursts.make(subject: subject, destination: drop, line: Bursts.hold(.keptStoppedByYou), notOutbound: 1),
        ]
    }

    /// The agent inside the helper form (a bot that acts, through `npx`), and inside "a program left over from …'s
    /// session" and "a program from …'s session" (through `curl`).
    static func agentBursts(_ name: String) throws -> [Burst] {
        let github = try Destinations.github()
        let drop = try Destinations.drop()
        let bot = try Subjects.bot(name)
        var bursts = [
            Bursts.make(subject: bot, destination: github, bytes: unknown, tools: ["npx"]),
            Bursts.make(subject: bot, destination: github, bytes: unknown, firstContact: .known(true), tools: ["npx"]),
            Bursts.make(subject: bot, destination: github, tools: ["npx"]),
            Bursts.make(subject: bot, destination: drop, line: Bursts.hold(.keptStoppedByYou), tools: ["npx"]),
        ]
        for root in [Observed<Bool>.known(false), .unknown(.notReported)] {
            let left = try Subjects.agent(name, rootRunning: root)
            bursts += [
                Bursts.make(subject: left, destination: github, bytes: unknown, tools: ["curl"]),
                Bursts.make(subject: left, destination: drop, line: Bursts.hold(.addedToScope), tools: ["curl"]),
                Bursts.make(subject: left, destination: github, line: .stopped(reason: .lockdown), tools: ["curl"]),
            ]
        }
        return bursts
    }

    /// The tool of the bot OpenClaw in the helper form at 1× and 4× and beside "through" at 16×, and in the brackets
    /// of "a program left over from Claude Code's session (…)".
    static func toolBursts(_ name: String) throws -> [Burst] {
        let github = try Destinations.github()
        let drop = try Destinations.drop()
        let tools = [name]
        var bursts: [Burst] = []
        for subject in try [Subjects.bot("OpenClaw"), Subjects.registered("Claude Code", rootRunning: .known(false))] {
            bursts += [
                Bursts.make(subject: subject, destination: github, bytes: unknown, tools: tools),
                Bursts.make(
                    subject: subject,
                    destination: github,
                    bytes: unknown,
                    firstContact: .known(true),
                    tools: tools
                ),
                Bursts.make(subject: subject, destination: github, tools: tools),
                Bursts.make(subject: subject, destination: drop, line: Bursts.hold(.keptStoppedByYou), tools: tools),
                Bursts.make(subject: subject, destination: github, line: .stopped(reason: .lockdown), tools: tools),
            ]
        }
        return bursts
    }

    /// A subject whose program runs as another account, whose sentence says so after its name (`decisions.md` #62 a):
    /// talked to, amounts, and the neutral words.
    static func otherAccountBursts(_ subject: Subject, tools: [String] = []) throws -> [Burst] {
        let other = try subject.ofAnotherAccount()
        let address = try Places.address(.ipv4(192, 0, 2, 17))
        return [
            Bursts.make(subject: other, destination: address, bytes: unknown, tools: tools),
            Bursts.make(subject: other, destination: address, tools: tools),
            Bursts.make(subject: other, destination: address, notOutbound: 1, tools: tools),
        ]
    }

    /// The scope's owner, in a hold you answered by adding the destination to its scope, in both families of words.
    static func ownerBursts(_ subject: Subject) throws -> [Burst] {
        let drop = try Destinations.drop()
        return [
            Bursts.make(subject: subject, destination: drop, line: Bursts.hold(.addedToScope)),
            Bursts.make(subject: subject, destination: drop, line: Bursts.hold(.addedToScope), notOutbound: 1),
        ]
    }
}
