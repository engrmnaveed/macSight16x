// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// A session's start, what its agent read, and the summary of what it did.
struct SessionInputsTests {
    // MARK: Session start

    /// One session start of the copy guide's sample day (§8).
    struct Start: Sendable, CustomTestStringConvertible {
        let line: String
        let agent: String
        let project: Observed<ObservedString>
        let time: Date

        var testDescription: String {
            line
        }
    }

    static let starts: [Start] = [
        Start(
            line: "09:12 Claude Code started working in acme-api",
            agent: "Claude Code",
            project: .known(ObservedString("acme-api")),
            time: SampleTime.at(9, 12)
        ),
        Start(
            line: "08:47 Claude Code started working in storefront-web",
            agent: "Claude Code",
            project: .known(ObservedString("storefront-web")),
            time: SampleTime.at(8, 47, 31)
        ),
        Start(
            line: "a session whose project was not reported",
            agent: "Claude Code",
            project: .unknown(.notReported),
            time: SampleTime.at(9, 12)
        ),
        Start(
            line: "a session whose project cannot be read at all",
            agent: "Codex",
            project: .unknown(.notCovered),
            time: SampleTime.at(8, 5)
        ),
    ]

    @Test(arguments: starts)
    func `every session start of the sample day can be made`(_ start: Start) throws {
        let subject = try Subjects.registered(start.agent, rule: .executablePath)
        let made = try SessionStart(subject: subject, project: start.project, start: start.time)
        #expect(made.project == start.project)
        #expect(made.start == start.time)
    }

    @Test(arguments: [UnknownReason.notCovered, .notReported])
    func `a project that is not known stays unknown, with its reason`(_ reason: UnknownReason) throws {
        let made = try SessionStart(
            subject: Subjects.registered("Claude Code"),
            project: .unknown(reason),
            start: SampleTime.at(9, 12)
        )
        #expect(made.project.unknownReason == reason)
        #expect(made.project != .known(ObservedString("")))
    }

    @Test func `a session start for a subject with no session is refused`() throws {
        #expect(throws: InputRefusal.subjectHasNoSession) {
            try SessionStart(
                subject: Subjects.observed("Zoom"),
                project: .known(ObservedString("acme-api")),
                start: SampleTime.at(9, 12)
            )
        }
    }

    // MARK: Sensitive reads

    @Test(arguments: SensitiveThing.allCases)
    func `every sensitive thing can be read by an agent`(_ thing: SensitiveThing) throws {
        let read = try SensitiveRead(
            subject: Subjects.registered("Claude Code"),
            thing: thing,
            time: SampleTime.at(9, 40)
        )
        #expect(read.thing == thing)
        #expect(read.time == SampleTime.at(9, 40))
    }

    @Test func `the sensitive things are the access ledger's keys, and no more`() {
        #expect(SensitiveThing.allCases.count == 8)
        #expect(SensitiveThing.allCases.contains(.awsCredentials))
    }

    // MARK: Session summary

    static func summary(
        services: Figure<Int>,
        newServices: Figure<Int>,
        sent: Figure<UInt64>,
        received: Figure<UInt64>,
        commands: Figure<Int>
    ) throws -> SessionSummary {
        try SessionSummary(
            subject: Subjects.registered("Claude Code"),
            services: services,
            newServices: newServices,
            sent: sent,
            received: received,
            commands: commands
        )
    }

    @Test func `the sample session summary can be made`() throws {
        let made = try Self.summary(
            services: Figure(.known(14), coverage: .exact),
            newServices: Figure(.known(2), coverage: .exact),
            sent: Figure(.known(3_400_000), coverage: .exact),
            received: Figure(.known(61_000_000), coverage: .exact),
            commands: Figure(.known(212), coverage: .exact)
        )
        #expect(made.services.value == .known(14))
        #expect(made.newServices.value == .known(2))
        #expect(made.sent.value == .known(3_400_000))
        #expect(made.received.value == .known(61_000_000))
        #expect(made.commands.value == .known(212))
    }

    @Test(arguments: [UnknownReason.notCovered, .notReported])
    func `a summary keeps each figure that is not known unknown, with its reason`(_ reason: UnknownReason) throws {
        let coverage: Coverage = reason == .notCovered ? .unavailable : .sampled
        let unknownCount = try Figure<Int>(.unknown(reason), coverage: coverage)
        let unknownSize = try Figure<UInt64>(.unknown(reason), coverage: coverage)
        let made = try Self.summary(
            services: Figure(.known(14), coverage: .sampled),
            newServices: unknownCount,
            sent: unknownSize,
            received: unknownSize,
            commands: unknownCount
        )
        #expect(made.newServices.value.unknownReason == reason)
        #expect(made.sent.value.unknownReason == reason)
        #expect(made.received.value.unknownReason == reason)
        #expect(made.commands.value.unknownReason == reason)
        #expect(made.newServices.value != .known(0))
        #expect(made.services.coverage == .sampled)
        #expect(made.sent.coverage == coverage)
    }

    @Test func `a count below zero is refused, and zero is not`() throws {
        let exact = try Figure<UInt64>(.known(0), coverage: .exact)
        for bad in [-1, Int.min] {
            let negative = try Figure<Int>(.known(bad), coverage: .exact)
            #expect(throws: InputRefusal.negativeCount) {
                try Self.summary(
                    services: negative,
                    newServices: Figure(.known(0), coverage: .exact),
                    sent: exact,
                    received: exact,
                    commands: Figure(.known(0), coverage: .exact)
                )
            }
            #expect(throws: InputRefusal.negativeCount) {
                try Self.summary(
                    services: Figure(.known(0), coverage: .exact),
                    newServices: Figure(.known(0), coverage: .exact),
                    sent: exact,
                    received: exact,
                    commands: negative
                )
            }
        }
        let zero = try Figure<Int>(.known(0), coverage: .exact)
        _ = try Self.summary(services: zero, newServices: zero, sent: exact, received: exact, commands: zero)
    }

    @Test func `a summary for a subject with no session is refused`() throws {
        let count = try Figure<Int>(.known(1), coverage: .exact)
        let size = try Figure<UInt64>(.known(1), coverage: .exact)
        #expect(throws: InputRefusal.subjectHasNoSession) {
            try SessionSummary(
                subject: Subjects.observed("Zoom"),
                services: count,
                newServices: count,
                sent: size,
                received: size,
                commands: count
            )
        }
    }

    // MARK: Printing

    @Test func `printing these inputs shows no name`() throws {
        let subject = try Subjects.observed("do-not-print-program")
        let session = try Subjects.bot("do-not-print-bot")
        let count = try Figure<Int>(.known(1), coverage: .exact)
        let size = try Figure<UInt64>(.known(1), coverage: .exact)
        let start = try SessionStart(
            subject: session,
            project: .known(ObservedString("do-not-print-project")),
            start: SampleTime.at(9, 12)
        )
        let read = SensitiveRead(subject: subject, thing: .sshKey, time: SampleTime.at(9, 40))
        let summary = try SessionSummary(
            subject: session,
            services: count,
            newServices: count,
            sent: size,
            received: size,
            commands: count
        )
        let printed: [(Any, String)] = [
            (start, "<session start>"),
            (read, "<sensitive read>"),
            (summary, "<session summary>"),
        ]
        for (input, placeholder) in printed {
            var dumped = ""
            dump(input, to: &dumped)
            #expect(String(describing: input) == placeholder)
            #expect(!dumped.contains("do-not-print"))
            #expect(Mirror(reflecting: input).children.isEmpty)
        }
    }
}
