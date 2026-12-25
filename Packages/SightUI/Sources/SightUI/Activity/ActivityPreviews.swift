// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// Lines as B3 draws them at 10:02 on the copy guide's sample day, for previews and the frame checks. Each name is
    /// given as a part of the line, so its place comes from how the line is put together, as `SightExplain`'s readings
    /// give it, never from searching the text. The sample names are the registry's or of one word, so the plain
    /// reading is the same text.
    enum ActivitySamples {
        /// 10:02 on the sample day, in UTC, the fixed formatter's zone (copy guide §8).
        static let now = GlanceSamples.now

        /// A part of a line: words of the sentence, a name, or the lead word, which a space follows.
        enum Part {
            case words(String)
            case name(String)
            case lead(String, ActivityLine.Notice)
        }

        /// A line put together from its parts, `minutesAgo` before `now`.
        static func line(
            _ id: UInt64,
            _ actor: ActivityLine.Actor,
            minutesAgo: Double,
            _ parts: [Part]
        ) -> ActivityLine {
            var text = ""
            var names: [Range<Int>] = []
            var lead: (Range<Int>, ActivityLine.Notice)?
            for part in parts {
                switch part {
                case let .lead(word, notice):
                    let start = text.unicodeScalars.count
                    text += word
                    lead = (start ..< text.unicodeScalars.count, notice)
                    text += " "
                case let .words(words):
                    text += words
                case let .name(name):
                    let start = text.unicodeScalars.count
                    text += name
                    names.append(start ..< text.unicodeScalars.count)
                }
            }
            return ActivityLine(
                id: ActivityLine.Identity(id),
                actor: actor,
                text: text,
                names: names,
                spoken: text,
                time: now.addingTimeInterval(-minutesAgo * 60),
                lead: lead?.0,
                notice: lead?.1
            )
        }

        /// B3's lines that the sample day gives as connection lines, newest first, with macOS's and an app's line for
        /// their marks.
        static let lines: [ActivityLine] = [
            line(9, .agent, minutesAgo: 1, [
                .name("Claude Code"),
                .words(" is talking to "),
                .name("Anthropic"),
                .words("."),
            ]),
            line(8, .agent, minutesAgo: 4, [
                .name("Cursor"),
                .words(" received 4.1 MB from "),
                .name("GitHub"),
                .words("."),
            ]),
            line(7, .agent, minutesAgo: 22, [
                .lead("Stopped:", .stopped),
                .name("Claude Code"),
                .words(" tried to send 1.2 MB to "),
                .name("files.drop.example"),
                .words(". You kept it stopped."),
            ]),
            line(6, .agent, minutesAgo: 31, [
                .name("Claude Code"),
                .words(" sent 2.1 MB to "),
                .name("GitHub"),
                .words("."),
            ]),
            line(5, .other, minutesAgo: 32, [
                .name("Safari"),
                .words(" received 11 MB."),
            ]),
            line(4, .agent, minutesAgo: 36, [
                .lead("New:", .new),
                .words("a tool "),
                .name("Claude Code"),
                .words(" ran ("),
                .name("npx"),
                .words(") contacted "),
                .name("Toolchain telemetry"),
                .words(" for the first time."),
            ]),
            line(3, .agent, minutesAgo: 48, [
                .name("Claude Code"),
                .words(" downloaded 38 MB from "),
                .name("npm"),
                .words("."),
            ]),
            line(2, .system, minutesAgo: 77, [
                .name("macOS"),
                .words(" received 2.8 MB from "),
                .name("api.team-chat.example"),
                .words("."),
            ]),
            line(1, .bot, minutesAgo: 412, [
                .name("OpenClaw"),
                .words(" talked to "),
                .name("Gmail"),
                .words(" and "),
                .name("Telegram"),
                .words("."),
            ]),
        ]

        /// The time Sight was not running on the sample day, 03:25 to 07:41, as a gap's line.
        static let gaps = [ActivityGapLine(
            from: now.addingTimeInterval(-397 * 60),
            to: now.addingTimeInterval(-141 * 60),
            reason: .known(.notRunning),
            now: now,
            formatter: FixedRendering.formatter
        )]

        /// The timeline of the sample lines at 1×, with the gap.
        static let timeline = ActivityTimeline(lines: lines, now: now, depth: .glance, gaps: gaps)
    }

    /// The Activity section's parts as the frames draw them, for previews, the frame checks and the reference images.
    @MainActor
    enum ActivityPreviewContent {
        /// A size of the content area: the first window's 972 × 708.
        static let first = WindowLayout.detailSize(window: WindowLayout.firstSize)

        /// The section in the content area, the part the app passes to the window, drawn whole, with a row of the table
        /// selected or none, and with what is open in the timeline.
        static func content(
            _ page: ActivityPage?,
            depth: Depth = .glance,
            size: CGSize = first,
            selection: ActivityLine.Identity? = nil,
            opened: ActivityOpened = ActivityOpened()
        ) -> some View {
            WindowContentArea {
                ActivitySectionView(page: page, selection: .constant(selection), initiallyOpened: opened)
            }
            .environment(\.sightDepth, depth)
            .environment(\.activityTimelineScrolls, false)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
            .frameProbe("content")
        }

        /// The timeline at its own height at a width, every line of its open hours drawn.
        static func whole(
            _ timeline: ActivityTimeline = ActivitySamples.timeline,
            width: CGFloat = first.width,
            opened: ActivityOpened = ActivityOpened()
        ) -> some View {
            ActivityTimelineView(timeline, filter: .all, opened: .constant(opened))
                .environment(\.activityTimelineScrolls, false)
                .frame(width: width)
                .background(SightColor.surface0)
        }
    }

    #Preview("B3, light") {
        WindowPreviewFrame(scheme: .light) { ActivityPreviewContent.content(.timeline(ActivitySamples.timeline)) }
    }

    #Preview("B3, dark") {
        WindowPreviewFrame(scheme: .dark) { ActivityPreviewContent.content(.timeline(ActivitySamples.timeline)) }
    }

    #Preview("F2, Unavailable") {
        WindowPreviewFrame(scheme: .light) { ActivityPreviewContent.content(.unavailable) }
    }

    #Preview("F2, Loading") {
        WindowPreviewFrame(scheme: .light) { ActivityPreviewContent.content(nil) }
    }

    #Preview("F2, Empty") {
        WindowPreviewFrame(scheme: .light) {
            ActivityPreviewContent.content(
                .timeline(ActivityTimeline(lines: [], now: ActivitySamples.now, depth: .glance))
            )
        }
    }

#endif
