// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import Testing

/// The sample day's 1× timeline at 10:02, as the timeline reads demo mode's inputs before the sample day is reshaped
/// to read as the copy guide's (M2-11's third piece). It is pinned whole, so that a change to the inputs, the grouper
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
            context: Activity.context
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

    /// The pinned lines at 10:02, newest first.
    static let pinned: [Row] = [
        Row("10:01", "Claude Code is talking to Anthropic."),
        Row("10:00", "Cursor is talking to Anthropic."),
        Row("09:58", "Cursor received 4.1 MB from GitHub."),
        Row("09:58", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:57", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:57", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:55", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:55", "Claude Code received 333 KB from GitHub."),
        Row("09:53", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:52", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:52", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:51", "Claude Code received 333 KB from GitHub."),
        Row("09:50", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:50", "Cursor received 675 KB from GitHub."),
        Row("09:50", "Claude Code received 134 KB from GitHub."),
        Row("09:49", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:47", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:47", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:47", "Claude Code received 333 KB from GitHub."),
        Row("09:46", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:45", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:43", "Claude Code received 3.5 MB from GitHub."),
        Row("09:42", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:42", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:42", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:42", "Claude Code sent 191 KB to Anthropic and received 1.3 MB."),
        Row("09:41", "Cursor received 675 KB from GitHub."),
        Row("09:40", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:40", "Stopped: Claude Code tried to send 1.2 MB to files.drop.example. You kept it stopped."),
        Row("09:39", "Claude Code received 333 KB from GitHub."),
        Row("09:39", "Codex received 333 KB from GitHub."),
        Row("09:39", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:38", "Claude Code received 134 KB from GitHub."),
        Row("09:37", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:37", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:36", "Claude Code sent 2.0 KB to Sample service 6 and received 6.0 KB."),
        Row("09:35", "Claude Code received 333 KB from GitHub."),
        Row("09:35", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:35", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:35", "Claude Code sent 2.0 KB to Sample service 5 and received 6.0 KB."),
        Row("09:34", "Claude Code sent 2.0 KB to Sample service 4 and received 6.0 KB."),
        Row("09:33", "Claude Code sent 2.0 KB to Sample service 3 and received 6.0 KB."),
        Row("09:32", "Cursor received 675 KB from GitHub."),
        Row("09:32", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:32", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:32", "Claude Code sent 191 KB to Anthropic and received 1.3 MB."),
        Row("09:32", "Claude Code sent 2.0 KB to Sample service 2 and received 6.0 KB."),
        Row("09:31", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:31", "Claude Code sent 2.1 MB to GitHub and received 3.5 MB."),
        Row("09:31", "Claude Code sent 2.0 KB to Sample service 1 and received 6.0 KB."),
        Row("09:30", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:30", "Safari received 11 MB from Sample service 8."),
        Row("09:30", "OpenClaw is talking to Telegram."),
        Row("09:28", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:28", "Claude Code received 333 KB from GitHub."),
        Row("09:27", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:26", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:26", "New: a tool Claude Code ran (npx) contacted Toolchain telemetry for the first time."),
        Row("09:26", "Claude Code received 134 KB from GitHub."),
        Row("09:25", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:25", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:24", "Claude Code received 333 KB from GitHub."),
        Row("09:24", "Cursor received 675 KB from GitHub."),
        Row("09:22", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:22", "Claude Code sent 191 KB to Anthropic and received 1.3 MB."),
        Row("09:21", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:21", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:21", "Claude Code downloaded 2.1 MB from PyPI."),
        Row("09:20", "Codex received 333 KB from GitHub."),
        Row("09:20", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:20", "Safari received 11 MB from Sample service 7."),
        Row("09:20", "Claude Code received 3.5 MB from GitHub."),
        Row("09:18", "Claude Code sent 15 KB to staging.acme-api.example and received 43 KB."),
        Row("09:17", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:16", "Claude Code received 333 KB from GitHub."),
        Row("09:16", "Claude Code sent 1.3 KB to a program on this Mac and received 11 KB."),
        Row("09:15", "Cursor received 675 KB from GitHub."),
        Row("09:15", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:15", "Spotify received 40 MB from Sample service 13."),
        Row("09:15", "Cursor sent 20 KB to Sample service 3 and received 100 KB."),
        Row("09:14", "Claude Code downloaded 38 MB from npm."),
        Row("09:13", "Claude Code received 468 KB from GitHub."),
        Row("09:12", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:12", "Claude Code sent 191 KB to Anthropic and received 1.3 MB."),
        Row("09:10", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:10", "Safari received 11 MB from Sample service 6."),
        Row("09:10", "OpenClaw received 750 KB from Gmail."),
        Row("09:10", "Cursor sent 20 KB to Sample service 2 and received 100 KB."),
        Row("09:07", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:07", "Cursor received 675 KB from GitHub."),
        Row("09:05", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:05", "Slack received 15 MB from Sample service 10."),
        Row("09:05", "Cursor sent 20 KB to Sample service 1 and received 100 KB."),
        Row("09:02", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:02", "Codex received 333 KB from GitHub."),
        Row("09:02", "Mail received 5.0 MB from Gmail."),
        Row("09:00", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("09:00", "Safari received 11 MB from Sample service 5."),
        Row("08:58", "Cursor received 675 KB from GitHub."),
        Row("08:57", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("08:55", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("08:52", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("08:52", "Cursor downloaded 3.2 MB from npm."),
        Row("08:50", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("08:50", "Safari received 11 MB from Sample service 4."),
        Row("08:50", "Cursor received 675 KB from GitHub."),
        Row("08:48", "Cursor sent 20 KB to Anthropic and received 167 KB."),
        Row("08:45", "macOS received 2.8 MB from Sample service 12."),
        Row("08:43", "Codex received 333 KB from GitHub."),
        Row("08:43", "Xcode received 6.0 MB from Sample service 16."),
        Row("08:42", "Xcode received 6.0 MB from Sample service 15."),
        Row("08:41", "Xcode received 8.0 MB from Sample service 14."),
        Row("08:40", "Safari received 11 MB from Sample service 3."),
        Row("08:30", "Mail received 10 MB from Sample service 11."),
        Row("08:30", "Safari received 11 MB from Sample service 2."),
        Row("08:30", "Codex sent 20 KB to Sample service 3 and received 100 KB."),
        Row("08:24", "Codex received 333 KB from GitHub."),
        Row("08:20", "Safari received 11 MB from Sample service 1."),
        Row("08:20", "Codex sent 20 KB to Sample service 2 and received 100 KB."),
        Row("08:15", "Spotify received 40 MB from Sample service 12."),
        Row("08:10", "Codex sent 20 KB to Sample service 1 and received 100 KB."),
        Row("08:06", "Codex received 333 KB from GitHub."),
        Row("08:05", "Slack received 15 MB from Sample service 9."),
        Row("08:02", "Mail received 5.0 MB from Gmail."),
        Row("08:00", "macOS received 2.8 MB from Sample service 11."),
        Row("07:30", "OpenClaw sent 20 KB to Sample service 7 and received 100 KB."),
        Row("07:15", "macOS received 2.8 MB from Sample service 10."),
        Row("07:10", "OpenClaw received 750 KB from Gmail."),
        Row("07:00", "OpenClaw sent 20 KB to Sample service 6 and received 100 KB."),
        Row("06:30", "macOS received 2.8 MB from Sample service 9."),
        Row("06:30", "OpenClaw sent 20 KB to Sample service 5 and received 100 KB."),
        Row("06:00", "OpenClaw sent 20 KB to Sample service 4 and received 100 KB."),
        Row("05:45", "macOS received 2.8 MB from Sample service 8."),
        Row("05:30", "OpenClaw sent 20 KB to Sample service 3 and received 100 KB."),
        Row("05:10", "OpenClaw received 750 KB from Gmail."),
        Row("05:00", "macOS received 2.8 MB from Sample service 7."),
        Row("05:00", "OpenClaw sent 20 KB to Sample service 2 and received 100 KB."),
        Row("04:30", "OpenClaw sent 20 KB to Sample service 1 and received 100 KB."),
        Row("04:15", "macOS received 2.8 MB from Sample service 6."),
        Row("03:30", "macOS received 2.8 MB from Sample service 5."),
        Row("03:10", "OpenClaw sent 20 KB to Telegram and received 100 KB."),
        Row("03:10", "OpenClaw received 750 KB from Gmail."),
        Row("02:45", "macOS received 2.8 MB from Sample service 4."),
        Row("02:00", "macOS received 2.8 MB from Sample service 3."),
        Row("01:15", "macOS received 2.8 MB from Sample service 2."),
        Row("00:30", "macOS received 2.8 MB from Sample service 1."),
    ]
}
