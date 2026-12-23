// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What VoiceOver reads for a session's page (views.md §14.8), and the words under its timeline, which are put together
/// here too. The views attach these and compose nothing themselves, so each is pinned word for word by
/// `SessionSpokenTests`.
///
/// Every observed word comes from a plain reading. A lane is one element: its name, then its total and what stands out
/// on it with the time of each, so that a lane is heard as it is seen. The lines, the bars, the glyphs and the axis are
/// hidden: the readings say what they show.
enum SessionSpoken {
    /// How many marks or reads a lane's reading says one by one before it says how many more there are. A proposal.
    static let eventsRead = 10

    /// The header, a heading: the name, what it is, the project and the state, in the order drawn.
    static func header(_ header: AgentSessionHeader) -> SpokenElement {
        let parts = [header.name.spoken, chip(header.kind)] + [header.project].compactMap { $0?.spoken }
        return SpokenElement(label: VitalsText.listing(parts + [header.state.spoken]))
    }

    /// The chip's word.
    static func chip(_ kind: AgentSessionHeader.Kind) -> String {
        switch kind {
        case .agent: SessionText.agent
        case .bot: SessionText.bot
        }
    }

    // MARK: The lanes

    /// The Commands lane.
    static func commands(_ commands: AgentSessionTimeline.Commands) -> SpokenElement {
        switch commands {
        case let .seen(_, total): SpokenElement(label: SessionText.commands, value: total)
        case let .notWatched(words): SpokenElement(label: SessionText.commands, value: words)
        }
    }

    /// The Network lane: its total, the most data at once, then each mark with its time.
    static func network(
        _ timeline: AgentSessionTimeline,
        tallest: AgentSessionTimeline.Bar?,
        formatter: SightFormatter
    ) -> SpokenElement {
        switch timeline.network {
        case let .seen(_, marks, total):
            let most = tallest.flatMap { bar in
                bar.amount.known.map { bytes in
                    SessionText.mostData(
                        formatter.byteSize(bytes),
                        at: time(bar.start, in: timeline, formatter: formatter),
                        isAtLeast: bar.amount.isLowerBound
                    )
                }
            }
            let events = events(marks, in: timeline, formatter: formatter) { ($0.time, $0.spoken) }
            let figures = VitalsText.sentences([total] + [most].compactMap(\.self))
            return SpokenElement(label: SessionText.network, value: ([figures] + events).joined(separator: " "))
        case let .notWatched(words):
            return SpokenElement(label: SessionText.network, value: words)
        }
    }

    /// The Files lane, or the line in its place: its total, then each read with its time.
    static func files(_ timeline: AgentSessionTimeline, formatter: SightFormatter) -> SpokenElement {
        switch timeline.files {
        case let .seen(reads, total):
            let events = events(reads, in: timeline, formatter: formatter) { read in
                (read.time, VitalsText.sentences([read.words.spoken]))
            }
            let figures = VitalsText.sentences([total])
            return SpokenElement(label: SessionText.files, value: ([figures] + events).joined(separator: " "))
        case let .notWatched(words):
            return SpokenElement(label: SessionText.files, value: words)
        }
    }

    /// Events by time, each as its time and its sentence, and how many more there are.
    private static func events<Event>(
        _ events: [Event],
        in timeline: AgentSessionTimeline,
        formatter: SightFormatter,
        reading: (Event) -> (time: Date, sentence: String)
    ) -> [String] {
        let all = events.map(reading).sorted { $0.time < $1.time }
        let read = all.prefix(eventsRead).map { event in
            VitalsText.sentences([time(event.time, in: timeline, formatter: formatter)]) + " " + event.sentence
        }
        let rest = all.count - read.count
        return read + (rest > 0 ? [VitalsText.sentences([SessionText.moreEvents(formatter.count(rest))])] : [])
    }

    /// The time of something on a lane: the clock time, with its day where that is not the day the span ends on, so
    /// that two events at one time of two days are told apart.
    static func time(_ time: Date, in timeline: AgentSessionTimeline, formatter: SightFormatter) -> String {
        let clock = formatter.clockTime(time)
        guard !formatter.calendar.isDate(time, inSameDayAs: timeline.span.upperBound) else { return clock }
        return SessionText.time(clock, on: formatter.day(time, now: timeline.today, context: .middleOfSentence))
    }

    // MARK: The words of the timeline that depend on how it came out

    /// A mark's word: its status, with how many when it stands for more than one.
    static func word(_ mark: SessionTimelineLayout.Mark, formatter: SightFormatter) -> String {
        mark.count == 1
            ? SessionText.mark(mark.notice)
            : SessionText.marks(mark.notice, count: formatter.count(mark.count))
    }

    /// The label of a time on the axis: the clock time, or the day where one starts.
    static func label(
        _ tick: SessionAxis.Tick,
        in timeline: AgentSessionTimeline,
        formatter: SightFormatter
    ) -> String {
        tick.startsDay ? formatter.day(tick.time, now: timeline.today) : formatter.clockTime(tick.time)
    }

    /// The label at the end of the axis.
    static func end(_ timeline: AgentSessionTimeline, formatter: SightFormatter) -> String {
        let time = formatter.clockTime(timeline.span.upperBound)
        return timeline.endsNow ? SessionText.now(time) : time
    }

    /// The line under the axis that says what the two scales are and what is missing, or `nil` where nothing is drawn
    /// and nothing is missing.
    static func scales(_ layout: SessionTimelineLayout, formatter: SightFormatter) -> String? {
        var sentences: [String] = []
        if let perLine = layout.commands.perLine {
            sentences.append(SessionText.perLine(formatter.count(perLine), isOne: perLine == 1))
        }
        if let tallest = layout.network.tallest, let bytes = tallest.amount.known {
            sentences.append(
                SessionText.tallestBar(formatter.byteSize(bytes), isAtLeast: tallest.amount.isLowerBound)
            )
        }
        if layout.network.hasLowerBounds {
            sentences.append(SessionText.lowerBounds)
        }
        if layout.hasUnknown {
            sentences.append(SessionText.unknown)
        }
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    // MARK: The ledger

    /// A row, as one element: its category on every row, whether or not it is drawn there, since a row read alone has
    /// no group above it; then its name with what goes with it, its status and its amount, in the order drawn.
    static func row(_ row: AgentSessionRow) -> SpokenElement {
        let destination = [row.group.title, row.name.spoken] + (row.detail.map { [$0.spoken] } ?? [])
        return SpokenElement(label: VitalsText.listing(destination + [row.statusText, row.amount]))
    }
}
