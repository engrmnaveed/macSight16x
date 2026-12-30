// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import Testing

/// The sample day's 1× timeline at 10:02, as the timeline reads demo mode's inputs, now that the day is reshaped so
/// that the copy guide's rows are among its lines in the guide's order (M2-11's third piece; `ActivityDemoTests` in
/// `SightPresentation` checks them through the feed). It is pinned whole, so that a change to the inputs, the grouper
/// or the words shows here, line by line, and is made knowingly.
struct DemoActivityTimelineTests {
    /// A line as the timeline gives it: its clock time and its sentence, in the styled reading.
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

    /// The lines at a moment, newest first.
    static func rows(at moment: Date, _ kind: SentenceReading.Kind = .styled) throws -> [Row] {
        let activity = try Activity.make()
        let lines = ConnectionTimeline.lines(
            of: BurstGrouper.group(activity.inputs(through: moment)),
            at: DemoActivity.watermark(at: moment),
            depth: .glance,
            context: Activity.context,
            verb: .talking
        )
        return lines.map { Row(Day.formatter.clockTime($0.time), $0.sentence.reading(kind).text) }
    }

    @Test func `the 1× lines at 10:02 read as pinned`() throws {
        let rows = try Self.rows(at: Day.now)
        #expect(rows.count == Self.pinned.count)
        for (index, (row, pinned)) in zip(rows, Self.pinned).enumerated() {
            #expect(row == pinned, "line \(index + 1)")
        }
    }

    /// The sample day names its agents by the registry, and its other actors, its tools and its hosts by one word each,
    /// so no line reads otherwise in the plain reading, which quotes an observed name of more than one word.
    @Test func `no line reads otherwise in the plain reading`() throws {
        #expect(try Self.rows(at: Day.now, .plain) == Self.rows(at: Day.now, .styled))
    }

    /// The pinned lines at 10:02, newest first. No line says which of its two sessions Claude Code is in: those that
    /// send 20 KB, the one to npm at 08:52 and the one at 10:00 are the session's in storefront-web (M2-41). Cursor's
    /// own are the nine to GitHub.
    static let pinned: [Row] = [
        Row("10:01", "Claude Code is talking to Anthropic."),
        Row("10:00", "Claude Code is talking to Anthropic."),
        Row("09:58", "Cursor received 4.1 MB from GitHub."),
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
        Row("09:40", "Stopped: Claude Code tried to send 1.2 MB to files.drop.example. You kept it stopped."),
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
        Row("09:31", "Claude Code sent 2.1 MB to GitHub."),
        Row("09:31", "Claude Code sent 2.0 KB to cdn.static-assets.example and received 6.0 KB."),
        Row("09:30", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:30", "macOS received 2.8 MB from audio.music-cdn.example."),
        Row("09:30", "Safari received 11 MB."),
        Row("09:30", "OpenClaw is talking to Telegram."),
        Row("09:28", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:28", "Claude Code received 468 KB from GitHub."),
        Row("09:27", "Claude Code sent 20 KB to Anthropic and received 167 KB."),
        Row("09:26", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:26", "New: a tool Claude Code ran (npx) contacted Toolchain telemetry for the first time."),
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
        Row("09:14", "Claude Code downloaded 38 MB from npm."),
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
        // The day's possible agent, named as its program: nothing says it is an agent, and none of its lines is New.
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
        Row("08:05", "Slack received 15 MB from api.team-chat.example."),
        Row("08:02", "Mail received 5.0 MB from Gmail."),
        Row("08:00", "macOS received 2.8 MB from docs.reference-pages.example."),
        Row("07:50", "OpenClaw received 1.0 MB from Gmail."),
        Row("07:45", "macOS received 2.8 MB from images.media-host.example."),
        Row("03:10", "OpenClaw talked to Gmail and Telegram."),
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
