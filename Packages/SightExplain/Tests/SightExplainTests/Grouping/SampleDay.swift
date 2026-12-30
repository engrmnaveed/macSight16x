// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The connections of the copy guide's sample day (§8), made once with one subject for each actor all day, as an
/// adapter would make them and a store would give them, its two session starts, and the read of the credentials file.
///
/// They are the input tests' (`ConnectionActivityTests.samples`), at B4's seconds and with the amounts of B4 and
/// design-outcome §10, with the hold sent twice: as it was held, and as it was kept stopped. Anthropic's connection is
/// seen open by the sampling provider at its latest look, 10:02. OpenClaw's night is seen by the sampling provider too,
/// which counts no bytes: the guide's 03:10 row names no amount, and lines are joined only where none is known (the
/// lead's ruling on M2-10's grouping), so B4's 14 KB and 210 KB for that row are not in the fixture.
///
/// Its verdicts are the demo's (`SamplePolicy` in `SightDemo`): the upload is held, then kept stopped; the telemetry a
/// tool reached is noted as new; every other connection passed, an agent's or a bot's in its actor's scope and
/// Cursor's, an app's, for having none. The session that began at 08:47 is Claude Code's too, and the guide's timeline
/// has no connection of it.
struct SampleDay {
    let claudeCode: Subject
    let cursor: Subject
    let openClaw: Subject
    let hold = HoldID()
    let inputs: [BurstGrouper.Input]
    let starts: [SessionStart]
    /// The read of the AWS credentials file at 09:39:55, 12 seconds before the hold ("The hold, in full").
    let reads: [SensitiveRead]

    init() throws {
        claudeCode = try Subjects.registered("Claude Code")
        cursor = try Inside.registered("Cursor")
        openClaw = try Subjects.bot("OpenClaw")
        inputs = try Self.claudeCode(claudeCode, hold) + Self.others(cursor, openClaw)
        let earlier = try Subject(
            id: claudeCode.id, session: SessionID(), kind: claudeCode.kind, name: claudeCode.name,
            basis: claudeCode.basis
        )
        starts = try [
            SessionStart(subject: claudeCode, project: .known(ObservedString("acme-api")), start: Self.at(9, 12, 20)),
            SessionStart(
                subject: earlier, project: .known(ObservedString("storefront-web")), start: Self.at(8, 47, 31)
            ),
        ]
        reads = [SensitiveRead(subject: claudeCode, thing: .awsCredentials, time: Self.at(9, 39, 55))]
    }

    /// The day as the store gives it at a moment: what it had read by then, and the watermark.
    func bursts(through time: Date) -> [Burst] {
        let read = inputs.filter { input in
            if case let .connection(record) = input {
                record.latestActivity <= time
            } else {
                false
            }
        }
        return BurstGrouper.group(read + [.watermark(SampleTime.watermark(time))])
    }

    static func at(_ hour: Int, _ minute: Int, _ second: Int) -> Date {
        SampleTime.at(hour, minute, second)
    }

    /// Claude Code's connections: Anthropic, the hold, GitHub, the telemetry a tool reached, and npm.
    static func claudeCode(_ agent: Subject, _ hold: HoldID) throws -> [BurstGrouper.Input] {
        let anthropic = try ConnectionActivityTests.service("anthropic", "Anthropic", host: "api.anthropic.com")
        let api = try DestinationTests.service("github", "GitHub", host: "api.github.com", category: "code-hosting")
        let drop = try Destination(
            naming: .host(DestinationTests.bound("files.drop.example")),
            claim: nil,
            category: nil,
            ownerKnown: false
        )
        let telemetry = try #require(ConnectionActivityTests.samples[5].build().first).destination
        let upload = Upload(id: ConnectionID(), hold: hold)
        return try [
            record(
                agent,
                anthropic,
                bytes: .unknown(.notCovered),
                from: at(10, 1, 12),
                seen: at(10, 2, 0),
                verdict: .pass,
                reason: .inScope,
                sampled: true
            ),
            upload.record(agent, drop, outcome: .waiting, end: nil),
            upload.record(agent, drop, outcome: .keptStoppedByYou, end: at(9, 40, 31)),
            record(
                agent,
                api,
                bytes: .known(ByteCounts(sent: 2_100_000, received: 38000)),
                from: at(9, 31, 18),
                end: at(9, 31, 30),
                verdict: .pass,
                reason: .inScope
            ),
            record(
                agent,
                telemetry,
                tool: .named(ObservedString("npx")),
                bytes: .known(ByteCounts(sent: 8000, received: 2000)),
                from: at(9, 26, 3),
                end: at(9, 26, 4),
                first: true,
                verdict: .note,
                reason: .scored
            ),
        ] + npmInstall(agent)
    }

    /// The 41 connections to npm at 09:14.
    static func npmInstall(_ agent: Subject) throws -> [BurstGrouper.Input] {
        let npm = try DestinationTests.service("npm", "npm", host: "registry.npmjs.org", category: "package-registries")
        return try (0 ..< 41).map { index in
            try record(
                agent,
                npm,
                tool: .named(ObservedString("npm")),
                bytes: .known(npmBytes(index)),
                from: at(9, 14, 2 + index),
                end: at(9, 14, 3 + index),
                verdict: .pass,
                reason: .inScope
            )
        }
    }

    /// The bytes of one of the 41 connections to npm, which add up to design-outcome §10's 120 KB sent and 38 MB
    /// received.
    static func npmBytes(_ index: Int) -> ByteCounts {
        let last = index == 40
        return ByteCounts(
            sent: last ? 120_000 - 40 * 2926 : 2926,
            received: last ? 38_000_000 - 40 * 926_829 : 926_829
        )
    }

    /// Cursor's download from GitHub, and OpenClaw's night.
    static func others(_ cursor: Subject, _ openClaw: Subject) throws -> [BurstGrouper.Input] {
        let github = try DestinationTests.service("github", "GitHub", host: "github.com", category: "code-hosting")
        let gmail = try ConnectionActivityTests.service(
            "gmail",
            "Gmail",
            host: "mail.google.com",
            category: "messaging"
        )
        let telegram = try ConnectionActivityTests.service(
            "telegram", "Telegram", host: "api.telegram.org", category: "messaging"
        )
        return try [
            record(
                cursor,
                github,
                bytes: .known(ByteCounts(sent: 4000, received: 4_100_000)),
                from: at(9, 58, 40),
                end: at(9, 58, 52),
                verdict: .pass,
                reason: .noScope
            ),
            record(
                openClaw,
                gmail,
                bytes: .unknown(.notCovered),
                from: at(3, 10, 44),
                end: at(3, 11, 20),
                verdict: .pass,
                reason: .inScope,
                sampled: true
            ),
            record(
                openClaw,
                telegram,
                bytes: .unknown(.notCovered),
                from: at(3, 10, 49),
                end: at(3, 11, 30),
                verdict: .pass,
                reason: .inScope,
                sampled: true
            ),
        ]
    }

    /// The upload `curl` tried at 09:40:07, as it was held and as it ended.
    struct Upload {
        let id: ConnectionID
        let hold: HoldID

        func record(
            _ agent: Subject,
            _ drop: Destination,
            outcome: HoldFacts.Outcome,
            end: Date?
        ) throws -> BurstGrouper.Input {
            try SampleDay.record(
                id: id, agent, drop, tool: .named(ObservedString("curl")),
                bytes: .known(ByteCounts(sent: 0, received: 0)), from: at(9, 40, 7), end: end, first: true,
                verdict: outcome == .waiting ? .hold : .stop, reason: .scored,
                hold: HoldFacts(id: hold, attempted: .known(1_200_000), outcome: outcome)
            )
        }
    }

    static func record(
        id: ConnectionID = ConnectionID(),
        _ subject: Subject,
        _ destination: Destination,
        tool: ConnectionActivity.Tool = .subjectItself,
        bytes: Observed<ByteCounts> = .known(ByteCounts(sent: 1000, received: 2000)),
        from start: Date,
        seen: Date? = nil,
        end: Date? = nil,
        first: Bool = false,
        verdict: Verdict? = nil,
        reason: ReasonCode? = nil,
        hold: HoldFacts? = nil,
        sampled: Bool = false
    ) throws -> BurstGrouper.Input {
        try .connection(ConnectionActivity(
            id: id,
            subject: subject,
            tool: tool,
            destination: destination,
            remote: Flow.remote(of: destination),
            direction: .known(.outbound),
            bytes: bytes,
            firstSeen: start,
            firstSeenIsStart: !sampled,
            lastSeen: seen ?? end ?? start,
            end: end.map { ConnectionEnd(time: $0, isExact: !sampled) },
            firstContact: ConnectionActivity.FirstContact(forActor: .known(first), forMac: .known(first)),
            verdict: verdict,
            reason: reason,
            hold: hold,
            coverage: sampled ? ConnectionActivityTests.samplingCoverage : ConnectionActivityTests.exactCoverage,
            interval: sampled ? .seconds(1) : nil
        ))
    }
}
