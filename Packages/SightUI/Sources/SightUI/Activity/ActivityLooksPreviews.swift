// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// Days that a source sees only by looking at intervals, for previews and the frame checks (views.md §13.8): lines
    /// that count addresses and open to them, and a day of so many lines that its hours fold.
    extension ActivitySamples {
        /// A line of a day of looks: who, and the words after the name. An address is words, as in every sentence:
        /// no program chooses its text.
        private static func looked(
            _ id: UInt64,
            _ name: String,
            _ actor: ActivityLine.Actor,
            minutesAgo: Double,
            _ words: String,
            addresses: ActivityAddresses? = nil
        ) -> ActivityLine {
            looked(id, actor, minutesAgo: minutesAgo, [.name(name), .words(words)], addresses: addresses)
        }

        /// A line of what a program is connected to now, first seen some minutes ago.
        private static func connected(
            _ id: UInt64,
            _ name: String,
            _ actor: ActivityLine.Actor,
            minutesAgo: Double,
            to address: String
        ) -> ActivityLine {
            looked(
                id, actor, minutesAgo: minutesAgo, [.name(name), .words(" is connected to \(address).")],
                isGoingOn: true, addresses: nil
            )
        }

        private static func looked(
            _ id: UInt64,
            _ actor: ActivityLine.Actor,
            minutesAgo: Double,
            _ parts: [Part],
            isGoingOn: Bool = false,
            addresses: ActivityAddresses?
        ) -> ActivityLine {
            let line = line(id, actor, minutesAgo: minutesAgo, parts)
            return ActivityLine(
                id: line.id, actor: line.actor, text: line.spoken,
                names: line.text.runs[ActivityNameRun.self].compactMap { place, range in
                    place.map { _ in scalars(of: range, in: line.text) }
                },
                spoken: line.spoken, time: line.time, isGoingOn: isGoingOn, addresses: addresses
            )
        }

        /// A range of a drawn text as offsets in its Unicode scalars.
        private static func scalars(
            of range: Range<AttributedString.Index>,
            in text: AttributedString
        ) -> Range<Int> {
            let all = text.unicodeScalars
            let lower = all.distance(from: all.startIndex, to: range.lowerBound)
            return lower ..< lower + all.distance(from: range.lowerBound, to: range.upperBound)
        }

        /// An address with the minutes before now it was first and last seen, or with no last while it is open.
        static func seen(_ text: String, _ first: Double, _ last: Double?) -> ActivityAddresses.Address {
            ActivityAddresses.Address(
                text: text,
                first: now.addingTimeInterval(-first * 60),
                last: last.map { now.addingTimeInterval(-$0 * 60) }
            )
        }

        /// The addresses of `openLine`.
        static let claudeAddresses = ActivityAddresses(listed: [
            seen("198.51.100.42", 27, 24), seen("2001:db8::1f", 29, 29), seen("203.0.113.43", 31, 31),
            seen("192.0.2.17", 33, 26), seen("104.16.3.35", 36, 36), seen("198.51.100.41", 37, 23),
            seen("198.51.100.40", 37, 5), seen("203.0.113.42", 41, 41), seen("192.0.2.14", 44, 40),
            seen("192.0.2.13", 46, 46), seen("192.168.1.20", 47, 46), seen("198.51.100.22", 49, 48),
            seen("198.51.100.21", 50, 23),
        ], more: nil)

        /// The line of `looks` that the pictures have open.
        static let openLine = looked(
            6, "Claude Code", .agent, minutesAgo: 50, " was connected to 13 addresses.", addresses: claudeAddresses
        )

        /// The sample day as a source that only looks at intervals sees it: one line for a program, a session and a
        /// tool in each hour, which opens to its addresses, and what Sight may have missed said once.
        static let looks = ActivityTimeline(
            lines: [
                connected(12, "Claude Code", .agent, minutesAgo: 1, to: "198.51.100.10"),
                connected(11, "Claude Code", .agent, minutesAgo: 2, to: "198.51.100.10"),
                connected(10, "OpenClaw", .bot, minutesAgo: 32, to: "198.51.100.70"),
                looked(9, "Claude Code", .agent, minutesAgo: 41, " was connected to a program on this Mac."),
                looked(
                    8, .agent, minutesAgo: 44,
                    [
                        .words("A tool "), .name("Claude Code"), .words(" ran ("), .name("curl"),
                        .words(") was connected to 2 addresses."),
                    ],
                    addresses: ActivityAddresses(listed: [
                        seen("203.0.113.77", 22, 22), seen("198.51.100.40", 44, 44),
                    ], more: nil)
                ),
                openLine,
                looked(5, "Safari", .other, minutesAgo: 62, " was online."),
                looked(
                    4, "Claude Code", .agent, minutesAgo: 74, " was connected to 2 addresses.",
                    addresses: ActivityAddresses(listed: [
                        seen("198.51.100.10", 74, 63), seen("104.16.3.35", 70, 68),
                    ], more: nil)
                ),
                looked(
                    3, "OpenClaw", .bot, minutesAgo: 412, " was connected to 2 addresses.",
                    addresses: ActivityAddresses(listed: [
                        seen("198.51.100.71", 412, 412), seen("198.51.100.70", 412, 411),
                    ], more: nil)
                ),
            ],
            now: now,
            depth: .glance,
            gaps: gaps,
            notes: [
                "Sight looks every 5 seconds, so short connections can be missed.",
                "Sight can't see lookups on this Mac, so it has no names for these addresses.",
            ],
            covers: .yourProcesses,
            mayHaveMissed: true
        )

        // MARK: A day told by hour

        /// The programs of `longDay`, the agents and the bot first, then what may be an agent, and the rest by name, as
        /// an hour lists them.
        private static let programs: [(name: String, actor: ActivityLine.Actor)] = [
            ("Claude Code", .agent), ("Codex", .agent), ("OpenClaw", .bot), ("aider", .other), ("Cursor", .other),
            ("Mail", .other), ("Safari", .other), ("Slack", .other), ("Spotify", .other), ("Xcode", .other),
        ]

        /// A time in `longDay` in which Sight was not running, 3:25 AM to 3:50 AM.
        private static let shortGap = ActivityGapLine(
            from: now.addingTimeInterval(-397 * 60), to: now.addingTimeInterval(-372 * 60),
            reason: .known(.notRunning), now: now, formatter: FixedRendering.formatter
        )

        /// Midnight to 10:02 with 24 lines an hour, each program among them, one of the lines at 6:22 AM of a
        /// connection that is still open, and four lines in the present hour, three of them of what is open now.
        static let longDay: ActivityTimeline = {
            var lines: [ActivityLine] = []
            for hour in 0 ..< 10 {
                for place in 0 ..< 24 {
                    let minutesAgo = Double(602 - hour * 60 - place * 2)
                    guard !(372 ... 397).contains(minutesAgo) else { continue }
                    let id = UInt64(lines.count + 1)
                    lines.append(
                        hour == 6 && place == 11
                            ? connected(id, "Slack", .other, minutesAgo: minutesAgo, to: "198.51.100.90")
                            : longDayLine(id, place + hour, minutesAgo: minutesAgo)
                    )
                }
            }
            lines.append(longDayLine(UInt64(lines.count + 1), 0, minutesAgo: 2))
            for place in 0 ..< 3 {
                lines.append(connected(
                    UInt64(lines.count + 1), programs[place].name, programs[place].actor,
                    minutesAgo: Double(2 - place), to: "198.51.100.\(10 + place)"
                ))
            }
            let names = Dictionary(uniqueKeysWithValues: (0 ... 10)
                .map { (hour($0), hourPrograms(isPresent: $0 == 10)) })
            return ActivityTimeline(
                lines: lines.reversed(), now: now, depth: .glance, gaps: [shortGap], notes: looks.notes,
                covers: .yourProcesses, mayHaveMissed: true, programs: names
            )
        }()

        /// The first moment of an hour of `longDay`.
        static func hour(_ hour: Int) -> Date {
            now.addingTimeInterval(Double(hour * 60 - 602) * 60)
        }

        private static func longDayLine(_ id: UInt64, _ turn: Int, minutesAgo: Double) -> ActivityLine {
            let program = programs[turn % programs.count]
            guard program.name != "Safari" else {
                return looked(id, program.name, program.actor, minutesAgo: minutesAgo, " was online.")
            }
            let count = 2 + turn % 5
            // The one first seen last is at the top, as the product lists them.
            let addresses = (0 ..< count).reversed().map { place in
                seen("198.51.100.\(20 + place)", minutesAgo - Double(place) / 4, minutesAgo - 2)
            }
            return looked(
                id, program.name, program.actor, minutesAgo: minutesAgo, " was connected to \(count) addresses.",
                addresses: ActivityAddresses(listed: addresses, more: nil)
            )
        }

        /// The programs of an hour's lines: the three of the present hour, or three of the ten and how many more.
        private static func hourPrograms(isPresent: Bool) -> ActivityCellText {
            let end: [Part] = isPresent
                ? [.words(", and "), .name(programs[2].name)]
                : [.words(", "), .name(programs[2].name), .words(", and \(programs.count - 3) more")]
            let line = line(
                1, .agent, minutesAgo: 0, [.name(programs[0].name), .words(", "), .name(programs[1].name)] + end
            )
            return ActivityCellText(
                text: line.spoken,
                names: line.text.runs[ActivityNameRun.self].compactMap { place, range in
                    place.map { _ in scalars(of: range, in: line.text) }
                },
                spoken: line.spoken, style: .caption
            )
        }
    }

    #Preview("A day of looks, light") {
        WindowPreviewFrame(scheme: .light) { ActivityPreviewContent.content(.timeline(ActivitySamples.looks)) }
    }

    #Preview("A day of looks, a line open, dark") {
        WindowPreviewFrame(scheme: .dark) {
            ActivityPreviewContent.content(
                .timeline(ActivitySamples.looks), opened: ActivityOpened(lines: [ActivitySamples.openLine.rowID])
            )
        }
    }

    #Preview("A day told by hour, light") {
        WindowPreviewFrame(scheme: .light) { ActivityPreviewContent.content(.timeline(ActivitySamples.longDay)) }
    }

#endif
