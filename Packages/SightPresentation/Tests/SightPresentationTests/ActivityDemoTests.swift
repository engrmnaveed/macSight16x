// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightActorsCore
import SightCore
import SightDemo
import SightExplain
import SightNet
@testable import SightPresentation
import Testing

/// Demo mode's sample day as the Activity feed shows it at 1× (M2-11, third piece): the whole day, with the copy
/// guide's timeline (§8, "Timeline, newest first") among its lines, row for row in the guide's order, and each line
/// the guide does not print pinned (the lead's ruling D3: nothing is trimmed).
///
/// The feed reads the sample day as the app does: with the bundled agent registry and public suffix list, read from
/// this checkout, so the agents are named by the registry and the services by the demo's knowledge base; and with the
/// guide's 24-hour format on the sample day's clock (§7), so the lines read as the guide prints them.
///
/// Three of the guide's rows are not connections: the 09:39 read of the credentials file, and the session starts at
/// 09:12 and 08:47. Each is a line like the rest (views.md §13.13), in the guide's words, and Codex's start at 08:05,
/// which the guide does not print, is among the pinned lines.
@Suite(.hangCeiling)
@MainActor
struct ActivityDemoTests {
    // MARK: - The sample day, read as the app reads it

    /// The repository this checkout is.
    nonisolated static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightPresentationTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightPresentation
        .deletingLastPathComponent() // Packages
        .deletingLastPathComponent() // the repository

    /// A file's bytes. One that is not there fails the test that asks for it.
    nonisolated static func bytes(_ path: String) -> [UInt8] {
        do {
            return try [UInt8](Data(contentsOf: root.appending(path: path)))
        } catch {
            Issue.record(error, "\(path) could not be read")
            return []
        }
    }

    nonisolated static let suffixes: PublicSuffixList = {
        let list = bytes("Resources/Registry/public_suffix_list.dat")
        return PublicSuffixList(bundled: list, sha256: Array(SHA256.hash(data: list)))
    }()

    nonisolated static let registry: AgentRegistry? = try? AgentRegistry(
        decoding: bytes("Resources/Registry/agents.json")
    )

    /// The copy guide's examples: 24-hour, the day first, on the sample day's clock (UTC).
    nonisolated static let formatter = SightFormatter(
        locale: Locale(identifier: "en_GB"),
        calendar: Calendar(identifier: .gregorian),
        timeZone: .gmt
    )

    nonisolated static let context = SentenceContext(
        reserved: registry.map(ReservedNames.init(registry:)) ?? .withoutRegistry,
        suffixes: suffixes,
        formatter: formatter
    )

    nonisolated static let scenario = DemoScenario(now: DemoScenario.sampleNow(in: .gmt))

    /// The two clock times of the guide's sample day (§8, "Two clock times").
    enum Moment: CaseIterable, CustomTestStringConvertible {
        /// 10:02, "now" on every screen but those about the hold.
        case now
        /// 09:40:20, while the hold waits.
        case holdWaits

        var time: Date {
            switch self {
            case .now: ActivityDemoTests.scenario.now
            case .holdWaits: ActivityDemoTests.scenario.dayStart.addingTimeInterval(9 * 3600 + 40 * 60 + 20)
            }
        }

        var testDescription: String {
            self == .now ? "at 10:02" : "at 09:40:20"
        }
    }

    /// A line as the guide prints it: its clock time and its sentence.
    struct Row: Equatable, CustomTestStringConvertible {
        let time: String
        let sentence: String

        init(_ time: String, _ sentence: String) {
            self.time = time
            self.sentence = sentence
        }

        var testDescription: String {
            "\(time) \(sentence)"
        }
    }

    static func activity(seenBy observer: DemoObserver = .everything) throws -> DemoActivity {
        let registry: AgentRegistry = try #require(Self.registry, "the bundled agent registry was refused")
        return try DemoActivity(scenario: scenario, suffixes: suffixes, registry: registry, observer: observer)
    }

    /// The feed's lines at a moment, newest first, as a person reads them, from every source the app's demo mode gives:
    /// connections, session starts and reads.
    static func lines(at moment: Moment) async throws -> [Row] {
        let activity = try activity()
        let time = moment.time
        let feed = ActivityFeed.of(
            DemoDayTelling(scenario: scenario, activity: activity).source,
            sensitiveReads: { activity.sensitiveReads(through: $0) },
            context: context,
            now: { time }
        )
        feed.setShown(true)
        await feed.settle()
        guard case let .timeline(timeline) = feed.page else {
            Issue.record("no timeline \(moment)")
            return []
        }
        return timeline.lines.map { Row(formatter.clockTime($0.time), String($0.text.characters)) }
    }

    // MARK: - The guide's rows

    /// The time of the guide's row for the read of the credentials file.
    static let read = "09:39"

    /// The guide's timeline at a moment. At 10:02 the 09:40 row is the one the "Two clock times" paragraph gives; at
    /// 09:40:20 the rows are those up to then, with the 09:40 row's own "Held:" sentence.
    static func guideRows(at moment: Moment) throws -> [Row] {
        let rows = try CopyGuide.table(after: "**Timeline, newest first:**").map { cells in
            try Row(#require(cells.first), #require(cells.last))
        }
        let resolved = try CopyGuide.stoppedSentence()
        return rows.compactMap { row in
            guard moment == .now || row.time <= "09:40" else { return nil }
            guard let bracket = row.sentence.range(of: " (On 10:02 screens:") else { return row }
            return Row(row.time, moment == .now ? resolved : String(row.sentence[..<bracket.lowerBound]))
        }
    }

    /// The clock times of the sessions that start in the sample day by a moment: the guide's rows at those times are
    /// session starts.
    static func startTimes(at moment: Moment) throws -> Set<String> {
        try Set(activity().sessionStarts(through: moment.time).map { formatter.clockTime($0.start) })
    }

    /// Where each of `rows` is among `lines`, in order, each after the one before; `nil` for the first row not found
    /// after the one before it.
    static func places(of rows: [Row], in lines: [Row]) -> (found: [Int], missing: Row?) {
        var found: [Int] = []
        var from = 0
        for row in rows {
            guard let place = lines[from...].firstIndex(of: row) else { return (found, row) }
            found.append(place)
            from = place + 1
        }
        return (found, nil)
    }

    @Test(arguments: Moment.allCases)
    func `the feed gives every row of the guide's timeline, in the guide's order`(_ moment: Moment) async throws {
        let rows = try Self.guideRows(at: moment)
        #expect(rows.count == (moment == .now ? 10 : 8))
        let lines = try await Self.lines(at: moment)
        let (found, missing) = Self.places(of: rows, in: lines)
        #expect(missing == nil, "not found in its place: \(missing?.testDescription ?? "")")
        #expect(found.count == rows.count)
    }

    /// At 09:40:20 the hold waits: its line reads "Held: … Waiting for you.", and nothing later is in the feed yet.
    @Test func `while the hold waits, its line reads as held, and no line is later`() async throws {
        let lines = try await Self.lines(at: .holdWaits)
        let held = try #require(Self.guideRows(at: .holdWaits).first)
        #expect(held.time == "09:40")
        #expect(lines.contains(held))
        #expect(!lines.contains { $0.time > "09:40" })
    }

    /// The guide's row, once, between the guide's rows before and after it.
    @Test func `the read of the credentials file has its line`() async throws {
        let guide = try Self.guideRows(at: .now)
        let starts = try Self.startTimes(at: .now)
        let rows = guide.filter { !starts.contains($0.time) }
        let read = try #require(rows.first { $0.time == Self.read })
        let lines = try await Self.lines(at: .now)
        #expect(Self.places(of: rows, in: lines).missing == nil)
        #expect(lines.count(where: { $0.sentence == read.sentence }) == 1, "the day has one read")
    }

    /// The guide's two rows, each once, among the guide's connection rows.
    @Test func `the session starts have their lines`() async throws {
        let starts = try Self.startTimes(at: .now)
        #expect(starts.isSuperset(of: ["09:12", "08:47"]))
        let rows = try Self.guideRows(at: .now).filter { $0.time != Self.read }
        let started = rows.filter { starts.contains($0.time) }
        #expect(started.count == 2)
        let lines = try await Self.lines(at: .now)
        #expect(Self.places(of: rows, in: lines).missing == nil)
        for row in started {
            #expect(lines.count(where: { $0.sentence == row.sentence }) == 1, "\(row)")
        }
    }

    // MARK: - The lines the guide does not print

    /// Every line at 10:02 that is not one of the guide's rows, newest first: the rest of the day, which the guide does
    /// not print but demo mode shows whole (ruling D3).
    @Test func `the lines the guide does not print are as pinned`() async throws {
        let lines = try await Self.lines(at: .now)
        let found = try Set(Self.places(of: Self.guideRows(at: .now), in: lines).found)
        let others = lines.enumerated().filter { !found.contains($0.offset) }.map(\.element)
        #expect(others.count == Self.others.count)
        for (index, (line, pinned)) in zip(others, Self.others).enumerated() {
            #expect(line == pinned, "line \(index + 1)")
        }
    }
}

extension ActivityDemoTests {
    /// The lines at 10:02 that are not the guide's rows, newest first.
    static let others: [Row] = [
        // Claude Code's lines of 20 KB to Anthropic, and this one, are its session's in storefront-web.
        Row("10:00", "Claude Code is talking to Anthropic."),
        Row("09:58", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:57", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:57", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:56", "Claude Code received 468 KB from GitHub."),
        Row("09:55", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:53", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:53", "Claude Code received 333 KB from GitHub."),
        Row("09:52", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:52", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:50", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:50", "Cursor received 675 KB from GitHub."),
        Row("09:49", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:49", "Claude Code received 468 KB from GitHub."),
        // Another account's program, which the line says it is, with its address and no site name (decision 62).
        Row("09:48", "sync-helper, in another account on this Mac, sent 12 KB to 192.0.2.17 and received 48 KB."),
        Row("09:47", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:47", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:46", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:45", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:45", "Claude Code received 3.3 MB from GitHub."),
        Row("09:42", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:42", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:42", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:42", "Claude Code sent 191 KB to Anthropic and received 1.3 MB."),
        Row("09:41", "Cursor received 675 KB from GitHub."),
        Row("09:41", "Claude Code received 468 KB from GitHub."),
        Row("09:40", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:39", "Codex received 333 KB from GitHub."),
        Row("09:39", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:37", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:37", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:37", "Claude Code received 333 KB from GitHub."),
        Row("09:36", "Claude Code sent 2.0 KB to docs.reference-pages.example and received 6.0 KB."),
        Row("09:35", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:35", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:35", "Claude Code sent 2.0 KB to images.media-host.example and received 6.0 KB."),
        Row("09:34", "Claude Code sent 2.0 KB to search.web-index.example and received 6.0 KB."),
        Row("09:33", "Claude Code sent 2.0 KB to certs.trust-check.example and received 6.0 KB."),
        Row("09:33", "Claude Code received 3.5 MB from GitHub."),
        Row("09:32", "Cursor received 675 KB from GitHub."),
        Row("09:32", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:32", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:32", "Claude Code sent 191 KB to Anthropic and received 1.3 MB."),
        Row("09:32", "Claude Code sent 2.0 KB to files.object-store.example and received 6.0 KB."),
        Row("09:31", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:31", "Claude Code sent 2.0 KB to cdn.static-assets.example and received 6.0 KB."),
        Row("09:30", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:30", "macOS received 2.8 MB from audio.music-cdn.example."),
        Row("09:30", "Safari received 11 MB."),
        Row("09:30", "OpenClaw is talking to Telegram."),
        Row("09:28", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:28", "Claude Code received 468 KB from GitHub."),
        Row("09:27", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:26", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:25", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:25", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:25", "Claude Code received 333 KB from GitHub."),
        Row("09:24", "Cursor received 675 KB from GitHub."),
        Row("09:22", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:22", "Claude Code sent 191 KB to Anthropic and received 1.3 MB."),
        Row("09:21", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:21", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:21", "Claude Code downloaded 2.1 MB from PyPI."),
        Row("09:21", "Claude Code received 3.5 MB from GitHub."),
        Row("09:20", "Codex received 333 KB from GitHub."),
        Row("09:20", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:20", "Safari received 11 MB."),
        Row("09:18", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:17", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:17", "Claude Code received 333 KB from GitHub."),
        Row("09:16", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:15", "Cursor received 675 KB from GitHub."),
        Row("09:15", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:15", "macOS received 2.8 MB from imap.work-mail.example."),
        Row("09:15", "Spotify received 40 MB from cache.audio-stream.example."),
        Row("09:15", "Claude Code sent 20 KB to certs.trust-check.example and received 100 KB."),
        Row("09:13", "Claude Code received 468 KB from GitHub."),
        Row("09:12", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:12", "Claude Code sent 191 KB to Anthropic and received 1.3 MB."),
        Row("09:10", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:10", "Safari received 11 MB."),
        Row("09:10", "OpenClaw received 1.0 MB from Gmail."),
        Row("09:10", "Claude Code sent 20 KB to files.object-store.example and received 100 KB."),
        Row("09:07", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:07", "Cursor received 675 KB from GitHub."),
        Row("09:05", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:05", "Slack received 15 MB from files.chat-uploads.example."),
        Row("09:05", "Claude Code sent 20 KB to cdn.static-assets.example and received 100 KB."),
        Row("09:02", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:02", "Codex received 333 KB from GitHub."),
        Row("09:02", "Mail received 5.0 MB from Gmail."),
        Row("09:00", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:00", "macOS received 2.8 MB from files.chat-uploads.example."),
        Row("09:00", "Safari received 11 MB."),
        Row("08:58", "Cursor received 675 KB from GitHub."),
        Row("08:57", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("08:55", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("08:52", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("08:52", "Claude Code downloaded 3.2 MB from npm."),
        Row("08:50", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("08:50", "Safari received 11 MB."),
        Row("08:50", "Cursor received 675 KB from GitHub."),
        Row("08:48", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("08:45", "macOS received 2.8 MB from api.team-chat.example."),
        Row("08:43", "Codex received 333 KB from GitHub."),
        Row("08:43", "Xcode received 6.0 MB from symbols.debug-store.example."),
        Row("08:42", "Xcode received 6.0 MB from packages.code-index.example."),
        Row("08:41", "Xcode received 8.0 MB from updates.devtools.example."),
        Row("08:40", "Safari received 11 MB."),
        // The day's possible agent, named as its program.
        Row("08:38", "aider sent 15 KB to Anthropic and received 80 KB."),
        Row("08:36", "aider sent 15 KB to Anthropic and received 80 KB."),
        Row("08:34", "aider sent 15 KB to Anthropic and received 80 KB."),
        Row("08:30", "macOS received 2.8 MB from video.stream-host.example."),
        Row("08:30", "Mail received 10 MB from imap.work-mail.example."),
        Row("08:30", "Safari received 11 MB."),
        Row("08:30", "OpenClaw received 1.0 MB from Gmail."),
        Row("08:30", "Codex sent 20 KB to certs.trust-check.example and received 100 KB."),
        Row("08:24", "Codex received 333 KB from GitHub."),
        Row("08:20", "Safari received 11 MB."),
        Row("08:20", "Codex sent 20 KB to files.object-store.example and received 100 KB."),
        Row("08:15", "macOS received 2.8 MB from api.weather-feed.example."),
        Row("08:15", "Spotify received 40 MB from audio.music-cdn.example."),
        Row("08:10", "Codex sent 20 KB to cdn.static-assets.example and received 100 KB."),
        Row("08:06", "Codex received 333 KB from GitHub."),
        // A session's start, at the very instant of Slack's line: the event comes first, as in the 4× table.
        Row("08:05", "Codex started working in infra-scripts."),
        Row("08:05", "Slack received 15 MB from api.team-chat.example."),
        Row("08:02", "Mail received 5.0 MB from Gmail."),
        Row("08:00", "macOS received 2.8 MB from docs.reference-pages.example."),
        Row("07:50", "OpenClaw received 1.0 MB from Gmail."),
        Row("07:45", "macOS received 2.8 MB from images.media-host.example."),
        Row("02:55", "OpenClaw sent 20 KB to api.weather-feed.example and received 100 KB."),
        Row("02:45", "macOS received 2.8 MB from search.web-index.example."),
        Row("02:30", "OpenClaw sent 20 KB to docs.reference-pages.example and received 100 KB."),
        Row("02:05", "OpenClaw sent 20 KB to images.media-host.example and received 100 KB."),
        Row("02:00", "macOS received 2.8 MB from certs.trust-check.example."),
        Row("01:40", "OpenClaw sent 20 KB to search.web-index.example and received 100 KB."),
        Row("01:15", "macOS received 2.8 MB from files.object-store.example."),
        Row("01:15", "OpenClaw sent 20 KB to certs.trust-check.example and received 100 KB."),
        Row("00:50", "OpenClaw sent 20 KB to files.object-store.example and received 100 KB."),
        Row("00:30", "macOS received 2.8 MB from cdn.static-assets.example."),
        Row("00:25", "OpenClaw sent 20 KB to cdn.static-assets.example and received 100 KB."),
    ]
}
