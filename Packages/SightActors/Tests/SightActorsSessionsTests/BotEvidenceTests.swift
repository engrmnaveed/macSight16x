// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// Rule 5 (decision #60 f): whether an actor is a bot follows the registry alone. Being alive for 24 hours is evidence
// only for command-line and service agents, and never changes a scope. The same goes for a launch by `launchd`, which
// is also how every app on the Mac is started.

@Suite("What makes a session look unattended")
struct BotEvidenceTests {
    static let day: TimeInterval = 24 * 60 * 60
    static let process = SessionFixture.key(40)

    // The kind of a session is the registry's.

    @Test(arguments: [
        (RegistryEntry.Kind.agent, SessionKind.agent),
        (.bot, .bot),
    ])
    func `the kind of a session is the kind of its registry entry`(entry: RegistryEntry.Kind, kind: SessionKind) {
        #expect(SessionKind(registry: entry) == kind)
    }

    @Test func `an app has no sessions, so it has no session kind`() {
        #expect(SessionKind(registry: .app) == nil)
    }

    @Test func `every registry kind is accounted for`() {
        for entry in RegistryEntry.Kind.allCases {
            switch entry {
            case .agent: #expect(SessionKind(registry: entry) == .agent)
            case .bot: #expect(SessionKind(registry: entry) == .bot)
            case .app: #expect(SessionKind(registry: entry) == nil)
            }
        }
        #expect(Set(SessionKind.allCases) == [.agent, .bot])
    }

    // Being alive for more than 24 hours, for the surfaces where an agent is meant to be closed.

    @Test(arguments: [RegistryEntry.Surface.cli, .service])
    func `a command-line or service session is long-lived after more than a day`(surface: RegistryEntry.Surface) {
        func alive(_ observedFor: TimeInterval) -> Bool {
            UnattendedEvidence(host: .notKnown(.parentGone), surface: surface, observedFor: observedFor)
                .aliveForMoreThanADay
        }

        #expect(!alive(0))
        #expect(!alive(Self.day - 1))
        #expect(!alive(Self.day))
        #expect(alive(Self.day + 1))
        #expect(alive(30 * Self.day))
    }

    @Test(arguments: [RegistryEntry.Surface.desktop, .ide, .browser])
    func `a desktop, editor or browser session left open for days is not evidence of anything`(
        surface: RegistryEntry.Surface
    ) {
        let evidence = UnattendedEvidence(host: .notKnown(.parentGone), surface: surface, observedFor: 30 * Self.day)

        #expect(!evidence.aliveForMoreThanADay)
        #expect(!evidence.isAny)
    }

    @Test(arguments: [-1, -BotEvidenceTests.day, Double.nan, -Double.infinity])
    func `a time that is not a time since the start is not evidence`(observedFor: TimeInterval) {
        let evidence = UnattendedEvidence(host: .notKnown(.parentGone), surface: .cli, observedFor: observedFor)

        #expect(!evidence.aliveForMoreThanADay)
    }

    // Being started by launchd, for the same surfaces.

    @Test(arguments: [RegistryEntry.Surface.cli, .service])
    func `a command-line or service session started by launchd is unattended evidence`(surface: RegistryEntry.Surface) {
        let evidence = UnattendedEvidence(host: .launchd, surface: surface, observedFor: 1)

        #expect(evidence.startedByLaunchd)
        #expect(evidence.isAny)
    }

    @Test(arguments: [RegistryEntry.Surface.desktop, .ide, .browser])
    func `an app started by launchd is no evidence, since launchd starts every app`(surface: RegistryEntry.Surface) {
        let evidence = UnattendedEvidence(host: .launchd, surface: surface, observedFor: 1)

        #expect(!evidence.startedByLaunchd)
        #expect(!evidence.isAny)
    }

    @Test(arguments: [
        SessionHost.app(
            process: BotEvidenceTests.process,
            bundle: ObservedString("/Applications/X.app"),
            signing: .unknown(.notReported)
        ),
        .program(process: BotEvidenceTests.process, path: .unknown(.notReported)),
        .notKnown(.parentGone),
        .notKnown(.depthLimit),
    ])
    func `a session started from an app, a program or an unknown place was not started by launchd`(host: SessionHost) {
        let evidence = UnattendedEvidence(host: host, surface: .cli, observedFor: 1)

        #expect(!evidence.startedByLaunchd)
        #expect(!evidence.isAny)
    }

    @Test func `the two pieces of evidence are independent and either one is some`() {
        let both = UnattendedEvidence(host: .launchd, surface: .service, observedFor: Self.day + 1)
        let launched = UnattendedEvidence(host: .launchd, surface: .service, observedFor: 5)
        let long = UnattendedEvidence(host: .notKnown(.parentGone), surface: .service, observedFor: Self.day + 1)

        #expect(both.startedByLaunchd && both.aliveForMoreThanADay && both.isAny)
        #expect(launched.startedByLaunchd && !launched.aliveForMoreThanADay && launched.isAny)
        #expect(!long.startedByLaunchd && long.aliveForMoreThanADay && long.isAny)
    }

    @Test func `a day is twenty-four hours`() {
        #expect(UnattendedEvidence.longLived == 24 * 60 * 60)
    }

    // Nothing here is a scope: evidence is a plain value that no kind is made from.

    @Test func `an agent that has every piece of evidence is still an agent, and a bot with none is still a bot`() {
        let everything = UnattendedEvidence(host: .launchd, surface: .service, observedFor: 400 * Self.day)
        let nothing = UnattendedEvidence(host: .notKnown(.parentGone), surface: .cli, observedFor: 0)

        #expect(everything.startedByLaunchd && everything.aliveForMoreThanADay)
        #expect(!nothing.isAny)
        #expect(SessionKind(registry: .agent) == .agent)
        #expect(SessionKind(registry: .bot) == .bot)
    }

    @Test func `the evidence survives coding and the kind is a name`() throws {
        let evidence = UnattendedEvidence(host: .launchd, surface: .cli, observedFor: Self.day + 1)
        let decoded = try JSONDecoder().decode(UnattendedEvidence.self, from: JSONEncoder().encode(evidence))

        #expect(decoded == evidence)
        #expect(SessionKind.agent.rawValue == "agent")
        #expect(SessionKind.bot.rawValue == "bot")
    }
}
