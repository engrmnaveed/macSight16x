// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// One connection, as a sentence is built from it.
struct ConnectionActivityTests {
    // MARK: Helpers

    /// What a provider tells of a connection's bytes and direction, and exact in all else.
    static func coverage(bytes: Coverage, direction: Coverage) -> ConnectionCoverage {
        ConnectionCoverage(
            existence: .exact,
            process: .exact,
            remoteAddress: .exact,
            hostName: .exact,
            bytes: bytes,
            startAndEnd: .exact,
            direction: direction
        )
    }

    /// What a provider with exact facts can tell.
    static let exactCoverage = coverage(bytes: .exact, direction: .exact)

    /// A provider that cannot know bytes or direction.
    static let blindCoverage = coverage(bytes: .unavailable, direction: .unavailable)

    /// What the sampling provider can tell: no byte counts, a direction it infers, and times of looks.
    static let samplingCoverage = ConnectionCoverage(
        existence: .sampled,
        process: .sampled,
        remoteAddress: .sampled,
        hostName: .unavailable,
        bytes: .unavailable,
        startAndEnd: .sampled,
        direction: .inferred
    )

    /// A connection with the facts of an open, passing one, which a test changes one at a time.
    static func activity(
        subject: Subject,
        tool: ConnectionActivity.Tool = .subjectItself,
        destination: Destination,
        direction: Observed<Direction> = .known(.outbound),
        bytes: Observed<ByteCounts> = .known(ByteCounts(sent: 1000, received: 2000)),
        firstSeen: Date = SampleTime.at(10, 1),
        lastSeen: Date = SampleTime.at(10, 1),
        end: ConnectionEnd? = nil,
        firstContact: ConnectionActivity.FirstContact? = nil,
        verdict: Verdict? = nil,
        reason: ReasonCode? = nil,
        hold: HoldFacts? = nil,
        coverage: ConnectionCoverage = exactCoverage,
        interval: Duration? = nil,
        remote: Observed<Endpoint>? = nil
    ) throws -> ConnectionActivity {
        try ConnectionActivity(
            id: ConnectionID(),
            subject: subject,
            tool: tool,
            destination: destination,
            remote: remote ?? Flow.remote(of: destination),
            direction: direction,
            bytes: bytes,
            firstSeen: firstSeen,
            firstSeenIsStart: true,
            lastSeen: lastSeen,
            end: end,
            firstContact: firstContact ?? ConnectionActivity.FirstContact(
                forActor: .known(false),
                forMac: .known(false)
            ),
            verdict: verdict,
            reason: reason,
            hold: hold,
            coverage: coverage,
            interval: interval
        )
    }

    static func service(
        _ key: String,
        _ name: String,
        host: String,
        category: String = "model-providers"
    ) throws -> Destination {
        try DestinationTests.service(key, name, host: host, category: category)
    }

    @Test(arguments: samples)
    func `every connection of the sample day can be made`(_ sample: Sample) throws {
        let activities = try sample.build()
        #expect(!activities.isEmpty)
        #expect(Set(activities.map(\.id)).count == activities.count)
    }

    @Test func `a held connection and the same one kept stopped keep their hold and their verdict`() throws {
        let held = try #require(Self.samples[2].build().first)
        let stopped = try #require(Self.samples[3].build().first)
        #expect(held.verdict == .hold)
        #expect(held.hold?.outcome == .waiting)
        #expect(held.end == nil)
        #expect(stopped.verdict == .stop)
        #expect(stopped.hold?.outcome == .keptStoppedByYou)
        #expect(stopped.hold?.attempted == .known(1_200_000))
        #expect(stopped.end?.isExact == true)
    }

    @Test func `a tool and the subject's own program are different things`() throws {
        let named = try #require(Self.samples[5].build().first)
        let own = try #require(Self.samples[0].build().first)
        #expect(named.tool != own.tool)
        #expect(ConnectionActivity.Tool.subjectItself != .notKnown(.notReported))
        #expect(ConnectionActivity.Tool.notKnown(.notCovered) != .notKnown(.notReported))
    }
}

/// The connections of the copy guide's sample day, made as an adapter would.
extension ConnectionActivityTests {
    // MARK: The sample day's connections

    /// One connection the copy guide's sample day has (§8), made as an adapter would.
    struct Sample: Sendable, CustomTestStringConvertible {
        let line: String
        let build: @Sendable () throws -> [ConnectionActivity]

        var testDescription: String {
            line
        }
    }

    static let samples: [Sample] = [
        Sample(line: "10:01 Claude Code is talking to Anthropic") {
            try [activity(
                subject: Subjects.registered("Claude Code"),
                destination: service("anthropic", "Anthropic", host: "api.anthropic.com"),
                bytes: .unknown(.notCovered),
                end: nil,
                coverage: samplingCoverage,
                interval: .seconds(1)
            )]
        },
        Sample(line: "09:58 Cursor received 4.1 MB from GitHub") {
            try [activity(
                subject: Subjects.registered("Cursor", rule: .executablePath),
                destination: service("github", "GitHub", host: "github.com", category: "code-hosting"),
                bytes: .known(ByteCounts(sent: 12000, received: 4_100_000)),
                firstSeen: SampleTime.at(9, 58),
                lastSeen: SampleTime.at(9, 58, 20),
                end: ConnectionEnd(time: SampleTime.at(9, 58, 20), isExact: true)
            )]
        },
        Sample(line: "09:40 Held: Claude Code tried to send 1.2 MB to files.drop.example, waiting") {
            try [activity(
                subject: Subjects.registered("Claude Code"),
                tool: .named(ObservedString("curl")),
                destination: Destination(
                    naming: .host(DestinationTests.bound("files.drop.example")),
                    claim: nil,
                    category: nil,
                    ownerKnown: false
                ),
                bytes: .known(ByteCounts(sent: 0, received: 0)),
                firstSeen: SampleTime.at(9, 40, 7),
                lastSeen: SampleTime.at(9, 40, 7),
                firstContact: ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(true)),
                verdict: .hold,
                reason: .scored,
                hold: HoldFacts(id: HoldID(), attempted: .known(1_200_000), outcome: .waiting)
            )]
        },
        Sample(line: "09:40 Stopped: Claude Code tried to send 1.2 MB to files.drop.example, kept stopped by you") {
            try [activity(
                subject: Subjects.registered("Claude Code"),
                tool: .named(ObservedString("curl")),
                destination: Destination(
                    naming: .host(DestinationTests.bound("files.drop.example")),
                    claim: nil,
                    category: nil,
                    ownerKnown: false
                ),
                bytes: .known(ByteCounts(sent: 0, received: 0)),
                firstSeen: SampleTime.at(9, 40, 7),
                lastSeen: SampleTime.at(9, 40, 31),
                end: ConnectionEnd(time: SampleTime.at(9, 40, 31), isExact: true),
                firstContact: ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(true)),
                verdict: .stop,
                reason: .scored,
                hold: HoldFacts(id: HoldID(), attempted: .known(1_200_000), outcome: .keptStoppedByYou)
            )]
        },
        Sample(line: "09:31 Claude Code sent 2.1 MB to GitHub") {
            try [activity(
                subject: Subjects.registered("Claude Code"),
                destination: service("github", "GitHub", host: "api.github.com", category: "code-hosting"),
                bytes: .known(ByteCounts(sent: 2_100_000, received: 40000)),
                firstSeen: SampleTime.at(9, 31, 18),
                lastSeen: SampleTime.at(9, 31, 30),
                end: ConnectionEnd(time: SampleTime.at(9, 31, 30), isExact: true)
            )]
        },
        Sample(line: "09:26 New: a tool Claude Code ran (npx) contacted Toolchain telemetry for the first time") {
            try [activity(
                subject: Subjects.registered("Claude Code"),
                tool: .named(ObservedString("npx")),
                destination: Destination(
                    naming: .service(
                        ServiceKey("toolchain-telemetry"),
                        name: ServiceName(validated: ObservedString("Toolchain telemetry")),
                        host: .known(DestinationTests.bound("telemetry.toolchain.example"))
                    ),
                    claim: nil,
                    category: CategoryKey("analytics"),
                    ownerKnown: false
                ),
                firstSeen: SampleTime.at(9, 26, 3),
                lastSeen: SampleTime.at(9, 26, 4),
                firstContact: ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(true)),
                verdict: .note,
                reason: .inScopeNew
            )]
        },
        Sample(line: "09:14 Claude Code downloaded from npm, in 41 connections") {
            let subject = try Subjects.registered("Claude Code")
            let destination = try DestinationTests.service(
                "npm", "npm", host: "registry.npmjs.org", category: "package-registries"
            )
            return try (0 ..< 41).map { index in
                try activity(
                    subject: subject,
                    tool: .named(ObservedString("npm")),
                    destination: destination,
                    firstSeen: SampleTime.at(9, 14, 2 + index),
                    lastSeen: SampleTime.at(9, 14, 3 + index),
                    end: ConnectionEnd(time: SampleTime.at(9, 14, 3 + index), isExact: true)
                )
            }
        },
        Sample(line: "Stopped: Codex tried to reach an address Sight doesn't recognize (203.0.113.42)") {
            try [activity(
                subject: Subjects.registered("Codex"),
                destination: Destination(
                    naming: .address(.ipv4(203, 0, 113, 42), nameUnknown: .notReported),
                    claim: nil,
                    category: nil,
                    ownerKnown: false
                ),
                bytes: .known(ByteCounts(sent: 0, received: 0)),
                verdict: .stop,
                reason: .lockdown
            )]
        },
        Sample(line: "03:10 OpenClaw talked to Gmail and Telegram") {
            let bot = try Subjects.bot("OpenClaw")
            return try [
                activity(
                    subject: bot,
                    destination: service("gmail", "Gmail", host: "mail.google.com", category: "messaging"),
                    firstSeen: SampleTime.at(3, 10),
                    lastSeen: SampleTime.at(3, 10, 40)
                ),
                activity(
                    subject: bot,
                    destination: service("telegram", "Telegram", host: "api.telegram.org", category: "messaging"),
                    firstSeen: SampleTime.at(3, 10, 5),
                    lastSeen: SampleTime.at(3, 10, 50)
                ),
            ]
        },
        Sample(line: "Postgres on this Mac, from a connection the sampling provider saw") {
            try [activity(
                subject: Subjects.registered("Claude Code"),
                destination: Destination(
                    naming: .thisMac(name: ServiceName(validated: ObservedString("Postgres")), port: .known(5432)),
                    claim: nil,
                    category: nil,
                    ownerKnown: false
                ),
                direction: .known(.outbound),
                bytes: .unknown(.notCovered),
                coverage: samplingCoverage,
                interval: .seconds(1)
            )]
        },
    ]
}
