// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// The copy guide's timeline (§8), row by row: each has inputs that describe it, and the guide has no row without them.
///
/// The inputs only: no sentence is made here, so the words of a row do not matter, and a row whose words are to change
/// is still found. A row is found in the guide by its time.
struct SampleDayInputsTests {
    static let timeline = "**Timeline, newest first:**"

    /// A row of the timeline, with what an adapter would make for it.
    struct Row: Sendable, CustomTestStringConvertible {
        let time: String
        let what: String
        let build: @Sendable () throws -> [any Sendable]

        var testDescription: String {
            "\(time) \(what)"
        }
    }

    /// The connections of the sample day whose line starts with `prefix`.
    static func connections(startingWith prefix: String) throws -> [any Sendable] {
        let sample = try #require(ConnectionActivityTests.samples.first { $0.line.hasPrefix(prefix) })
        return try sample.build()
    }

    static let rows: [Row] = [
        Row(time: "10:01", what: "an open connection to Anthropic") { try connections(startingWith: "10:01") },
        Row(time: "09:58", what: "4.1 MB received from GitHub") { try connections(startingWith: "09:58") },
        Row(time: "09:40", what: "a held connection") { try connections(startingWith: "09:40 Held") },
        Row(time: "09:40", what: "the same connection, kept stopped") {
            try connections(startingWith: "09:40 Stopped")
        },
        Row(time: "09:39", what: "a read of the AWS credentials") {
            try [SensitiveRead(
                subject: Subjects.registered("Claude Code"),
                thing: .awsCredentials,
                time: SampleTime.at(9, 39, 55)
            )]
        },
        Row(time: "09:31", what: "2.1 MB sent to GitHub") { try connections(startingWith: "09:31") },
        Row(time: "09:26", what: "a first contact through a tool") { try connections(startingWith: "09:26") },
        Row(time: "09:14", what: "41 connections to npm") { try connections(startingWith: "09:14") },
        Row(time: "09:12", what: "a session start in acme-api") {
            try [SessionStart(
                subject: Subjects.registered("Claude Code"),
                project: .known(ObservedString("acme-api")),
                start: SampleTime.at(9, 12)
            )]
        },
        Row(time: "08:47", what: "a session start in storefront-web") {
            try [SessionStart(
                subject: Subjects.registered("Cursor", rule: .executablePath),
                project: .known(ObservedString("storefront-web")),
                start: SampleTime.at(8, 47, 31)
            )]
        },
        Row(time: "03:10", what: "a bot talking to Gmail and Telegram") { try connections(startingWith: "03:10") },
    ]

    @Test(arguments: rows)
    func `every row of the timeline has inputs, and the guide still has the row`(_ row: Row) throws {
        let cells = try CopyGuide.row(row.time, after: Self.timeline)
        #expect(cells.count == 2)
        let built = try row.build()
        #expect(!built.isEmpty)
    }

    @Test func `the guide's timeline has no row that these rows leave out`() throws {
        let times = Set(Self.rows.map(\.time))
        let text = try #require(String(validating: Repository.bytes(CopyGuide.path), as: UTF8.self))
        let lines = text.components(separatedBy: "\n")
        let start = try #require(lines.firstIndex { $0.hasPrefix(Self.timeline) })
        let guideTimes = lines[(start + 1)...]
            .drop { !$0.hasPrefix("|") }
            .prefix { $0.hasPrefix("|") }
            .dropFirst(2)
            .compactMap { $0.split(separator: "|").first?.trimmingCharacters(in: .whitespaces) }
        #expect(Set(guideTimes) == times)
    }

    // MARK: The other lines of section 3 that name events

    @Test func `the stopped line of the guide's section 3 has inputs`() throws {
        let stopped = try Self.connections(startingWith: "Stopped: Codex")
        #expect(stopped.count == 1)
        #expect(throws: Never.self) { try CopyGuide.pattern("Stopped") }
    }

    @Test func `the summary line of the guide's section 3 has inputs`() throws {
        let summary = try SessionSummary(
            subject: Subjects.registered("Claude Code"),
            services: Figure(.known(14), coverage: .exact),
            newServices: Figure(.known(2), coverage: .exact),
            sent: Figure(.known(3_400_000), coverage: .exact),
            received: Figure(.known(61_000_000), coverage: .exact),
            commands: Figure(.known(212), coverage: .exact)
        )
        #expect(summary.commands.value == .known(212))
        #expect(throws: Never.self) { try CopyGuide.pattern("Session summary") }
    }
}
