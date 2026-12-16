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
/// Three of the guide's rows are not connection lines, and each is a known issue that fails once its line exists, so
/// that the marker is taken out: the 09:39 read of the credentials file, and the session starts at 09:12 and 08:47.
/// Their words exist (`Sentence.sensitiveRead` and `Sentence.sessionStart`, views.md §12.8) and the 4× table has a
/// row for each (`ActivityEventRowFeedTests`, which holds the whole guide timeline at 4×), but the 1× timeline has no
/// line for them yet: a later piece makes them (ruling D12).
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

    /// A file's bytes, or none if it is not in this checkout.
    nonisolated static func bytes(_ path: String) -> [UInt8] {
        (try? Data(contentsOf: root.appending(path: path))).map { [UInt8]($0) } ?? []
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

    static func activity() throws -> DemoActivity {
        let registry: AgentRegistry = try #require(Self.registry, "the bundled agent registry was refused")
        return try DemoActivity(scenario: scenario, suffixes: suffixes, registry: registry)
    }

    /// The feed's lines at a moment, newest first, as a person reads them.
    static func lines(at moment: Moment) async throws -> [Row] {
        let activity = try activity()
        let time = moment.time
        let feed = ActivityFeed(
            source: ActivitySource { activity.inputs(through: $0) },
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

    /// The row whose words are not a connection's or a session start's.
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
    /// session starts, which are not lines of the feed yet (ruling D12).
    static func startTimes(at moment: Moment) throws -> Set<String> {
        try Set(activity().sessionStarts(through: moment.time).map { formatter.clockTime($0.start) })
    }

    /// The guide's rows that are connection lines: all but the read and the session starts.
    static func connectionRows(at moment: Moment) throws -> [Row] {
        let starts = try startTimes(at: moment)
        return try guideRows(at: moment).filter { $0.time != read && !starts.contains($0.time) }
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
    func `the feed gives the guide's connection rows in the guide's order`(_ moment: Moment) async throws {
        let rows = try Self.connectionRows(at: moment)
        #expect(rows.count == (moment == .now ? 7 : 5))
        let lines = try await Self.lines(at: moment)
        let (found, missing) = Self.places(of: rows, in: lines)
        #expect(missing == nil, "not found in its place: \(missing?.testDescription ?? "")")
        #expect(found.count == rows.count)
    }

    /// At 09:40:20 the hold waits: its line reads "Held: … Waiting for you.", and nothing later is in the feed yet.
    @Test func `while the hold waits, its line reads as held, and no line is later`() async throws {
        let lines = try await Self.lines(at: .holdWaits)
        let held = try #require(Self.connectionRows(at: .holdWaits).first)
        #expect(held.time == "09:40")
        #expect(lines.contains(held))
        #expect(!lines.contains { $0.time > "09:40" })
    }

    @Test func `the read of the credentials file has its line, once the 1× timeline has event lines`() async throws {
        let guide = try Self.guideRows(at: .now)
        let starts = try Self.startTimes(at: .now)
        let rows = guide.filter { !starts.contains($0.time) }
        #expect(rows.contains { $0.time == Self.read })
        let lines = try await Self.lines(at: .now)
        withKnownIssue("The 1× timeline has no lines for events that are not connections yet; the 4× table has rows.") {
            #expect(Self.places(of: rows, in: lines).missing == nil)
        }
    }

    @Test func `the session starts have their lines, once the 1× timeline has event lines`() async throws {
        let starts = try Self.startTimes(at: .now)
        #expect(starts.isSuperset(of: ["09:12", "08:47"]))
        let rows = try Self.guideRows(at: .now).filter { $0.time != Self.read }
        #expect(rows.count(where: { starts.contains($0.time) }) == 2)
        let lines = try await Self.lines(at: .now)
        withKnownIssue("The 1× timeline has no lines for session starts yet (ruling D12); the 4× table has rows.") {
            #expect(Self.places(of: rows, in: lines).missing == nil)
        }
    }

    // MARK: - The lines the guide does not print

    /// Every line at 10:02 that is not one of the guide's rows, newest first: the rest of the day, which the guide does
    /// not print but demo mode shows whole (ruling D3).
    @Test func `the lines the guide does not print are as pinned`() async throws {
        let lines = try await Self.lines(at: .now)
        let found = try Set(Self.places(of: Self.connectionRows(at: .now), in: lines).found)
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
        Row("10:00", "Cursor is talking to Anthropic."),
        Row("09:58", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:57", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:57", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:56", "Claude Code received 468 KB from GitHub."),
        Row("09:55", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:53", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:53", "Claude Code received 333 KB from GitHub."),
        Row("09:52", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:52", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:50", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:50", "Cursor received 675 KB from GitHub."),
        Row("09:49", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:49", "Claude Code received 468 KB from GitHub."),
        // Another account's program, with its address and no site name (decision 62).
        Row("09:48", "sync-helper sent 12 KB to an address Sight doesn't recognize (192.0.2.17) and received 48 KB."),
        Row("09:47", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:47", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:46", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:45", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:45", "Claude Code received 3.3 MB from GitHub."),
        Row("09:42", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:42", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:42", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:42", "Claude Code sent 191 KB to Anthropic and received 1.3 MB."),
        Row("09:41", "Cursor received 675 KB from GitHub."),
        Row("09:41", "Claude Code received 468 KB from GitHub."),
        Row("09:40", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:39", "Codex received 333 KB from GitHub."),
        Row("09:39", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:37", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:37", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:37", "Claude Code received 333 KB from GitHub."),
        Row("09:36", "Claude Code sent 2.0 KB to docs.reference-pages.example and received 6.0 KB."),
        Row("09:35", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:35", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:35", "Claude Code sent 2.0 KB to images.media-host.example and received 6.0 KB."),
        Row("09:34", "Claude Code sent 2.0 KB to search.web-index.example and received 6.0 KB."),
        Row("09:33", "Claude Code sent 2.0 KB to certs.trust-check.example and received 6.0 KB."),
        Row("09:33", "Claude Code received 3.5 MB from GitHub."),
        Row("09:32", "Cursor received 675 KB from GitHub."),
        Row("09:32", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:32", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:32", "Claude Code sent 191 KB to Anthropic and received 1.3 MB."),
        Row("09:32", "Claude Code sent 2.0 KB to files.object-store.example and received 6.0 KB."),
        Row("09:31", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:31", "Claude Code sent 2.0 KB to cdn.static-assets.example and received 6.0 KB."),
        Row("09:30", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:30", "macOS received 2.8 MB from audio.music-cdn.example."),
        Row("09:30", "Safari received 11 MB from video.stream-host.example."),
        Row("09:30", "OpenClaw is talking to Telegram."),
        Row("09:28", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:28", "Claude Code received 468 KB from GitHub."),
        Row("09:27", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:26", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:25", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:25", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:25", "Claude Code received 333 KB from GitHub."),
        Row("09:24", "Cursor received 675 KB from GitHub."),
        Row("09:22", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:22", "Claude Code sent 191 KB to Anthropic and received 1.3 MB."),
        Row("09:21", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:21", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:21", "Claude Code downloaded 2.1 MB from PyPI."),
        Row("09:21", "Claude Code received 3.5 MB from GitHub."),
        Row("09:20", "Codex received 333 KB from GitHub."),
        Row("09:20", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:20", "Safari received 11 MB from api.weather-feed.example."),
        Row("09:18", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:17", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:17", "Claude Code received 333 KB from GitHub."),
        Row("09:16", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:15", "Cursor received 675 KB from GitHub."),
        Row("09:15", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:15", "macOS received 2.8 MB from imap.work-mail.example."),
        Row("09:15", "Spotify received 40 MB from cache.audio-stream.example."),
        Row("09:15", "Cursor sent 20 KB to certs.trust-check.example and received 100 KB."),
        Row("09:13", "Claude Code received 468 KB from GitHub."),
        Row("09:12", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:12", "Claude Code sent 191 KB to Anthropic and received 1.3 MB."),
        Row("09:10", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:10", "Safari received 11 MB from docs.reference-pages.example."),
        Row("09:10", "OpenClaw received 1.0 MB from Gmail."),
        Row("09:10", "Cursor sent 20 KB to files.object-store.example and received 100 KB."),
        Row("09:07", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:07", "Cursor received 675 KB from GitHub."),
        Row("09:05", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:05", "Slack received 15 MB from files.chat-uploads.example."),
        Row("09:05", "Cursor sent 20 KB to cdn.static-assets.example and received 100 KB."),
        Row("09:02", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:02", "Codex received 333 KB from GitHub."),
        Row("09:02", "Mail received 5.0 MB from Gmail."),
        Row("09:00", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:00", "macOS received 2.8 MB from files.chat-uploads.example."),
        Row("09:00", "Safari received 11 MB from images.media-host.example."),
        Row("08:58", "Cursor received 675 KB from GitHub."),
        Row("08:57", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("08:55", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("08:52", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("08:52", "Cursor downloaded 3.2 MB from npm."),
        Row("08:50", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("08:50", "Safari received 11 MB from search.web-index.example."),
        Row("08:50", "Cursor received 675 KB from GitHub."),
        Row("08:48", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("08:45", "macOS received 2.8 MB from api.team-chat.example."),
        Row("08:43", "Codex received 333 KB from GitHub."),
        Row("08:43", "Xcode received 6.0 MB from symbols.debug-store.example."),
        Row("08:42", "Xcode received 6.0 MB from packages.code-index.example."),
        Row("08:41", "Xcode received 8.0 MB from updates.devtools.example."),
        Row("08:40", "Safari received 11 MB from certs.trust-check.example."),
        Row("08:30", "macOS received 2.8 MB from video.stream-host.example."),
        Row("08:30", "Mail received 10 MB from imap.work-mail.example."),
        Row("08:30", "Safari received 11 MB from files.object-store.example."),
        Row("08:30", "OpenClaw received 1.0 MB from Gmail."),
        Row("08:30", "Codex sent 20 KB to certs.trust-check.example and received 100 KB."),
        Row("08:24", "Codex received 333 KB from GitHub."),
        Row("08:20", "Safari received 11 MB from cdn.static-assets.example."),
        Row("08:20", "Codex sent 20 KB to files.object-store.example and received 100 KB."),
        Row("08:15", "macOS received 2.8 MB from api.weather-feed.example."),
        Row("08:15", "Spotify received 40 MB from audio.music-cdn.example."),
        Row("08:10", "Codex sent 20 KB to cdn.static-assets.example and received 100 KB."),
        Row("08:06", "Codex received 333 KB from GitHub."),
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

/// The copy guide (`docs/design/copy-guide.md`), read from this checkout so that the tests cannot drift from it.
enum CopyGuide {
    static let url = ActivityDemoTests.root.appending(path: "docs/design/copy-guide.md")

    /// The rows of the first table after the line that starts with `heading`, as cells without backticks. The header
    /// and the separator line are left out.
    static func table(after heading: String) throws -> [[String]] {
        let lines = try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n")
        let start = try #require(lines.firstIndex { $0.hasPrefix(heading) }, "no line starting with \(heading)")
        let table = lines[(start + 1)...].drop { !$0.hasPrefix("|") }.prefix { $0.hasPrefix("|") }
        return table.dropFirst(2).map { line in
            line.split(separator: "|", omittingEmptySubsequences: false)
                .dropFirst()
                .dropLast()
                .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "`", with: "") }
        }
    }

    /// The 09:40 line as 10:02 screens show it, from the "Two clock times" paragraph (§8).
    static func stoppedSentence() throws -> String {
        let text = try String(contentsOf: url, encoding: .utf8)
        let paragraph = try #require(
            text.components(separatedBy: "\n").first { $0.hasPrefix("**Two clock times.**") },
            "no \"Two clock times\" paragraph"
        )
        let start = try #require(paragraph.range(of: "the 09:40 line reads \""), "no 09:40 line in the paragraph")
        let rest = paragraph[start.upperBound...]
        let end = try #require(rest.range(of: "\""), "the 09:40 line is not closed")
        return String(rest[..<end.lowerBound])
    }
}
