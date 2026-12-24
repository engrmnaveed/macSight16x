// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What a session did over time, as B7's timeline draws it (views.md §14.8): three lanes over one span.
///
/// Times and amounts are values, since where they fall depends on the width of the view (`SessionTimelineLayout`). The
/// words beside a lane arrive made, and a lane whose total nothing says has none: it is never filled in here. A lane
/// that could not be watched says so in words and draws nothing, so an empty lane always means that nothing happened.
public struct AgentSessionTimeline: Sendable, Hashable {
    /// The time the timeline covers: the session's, or for a bot today's so far.
    public let span: ClosedRange<Date>

    /// Whether the span ends now, so that its end reads "10:02 AM, now".
    public let endsNow: Bool

    /// What the span is, in words: "9:12 AM to now".
    public let caption: String

    /// The Commands lane.
    public let commands: Commands

    /// The Network lane.
    public let network: Network

    /// The Files lane.
    public let files: Files

    /// Makes a timeline.
    public init(
        span: ClosedRange<Date>,
        endsNow: Bool,
        caption: String,
        commands: Commands,
        network: Network,
        files: Files
    ) {
        self.span = span
        self.endsNow = endsNow
        self.caption = caption
        self.commands = commands
        self.network = network
        self.files = files
    }

    /// The day the timeline's days are told from: the span's end while that is the present. A span that ended does not
    /// say which day is today, so its days are told from three days after its end, which writes each as its date and
    /// never as "Today" or "Yesterday".
    var today: Date {
        endsNow ? span.upperBound : span.upperBound.addingTimeInterval(3 * 86400)
    }

    // MARK: Commands

    /// The Commands lane: how densely commands ran, or why that is not known.
    public enum Commands: Sendable, Hashable {
        /// Stretches of the span with how many commands ran in each, and all of them in words ("212 commands"), or
        /// `nil` where nothing says how many.
        case seen([Band], total: String?)
        /// Commands could not be watched, with the reason in words.
        case notWatched(String)
    }

    /// A stretch of time and how many commands ran in it.
    public struct Band: Sendable, Hashable {
        /// When the stretch starts.
        public let start: Date
        /// When it ends.
        public let end: Date
        /// How many commands ran in it. Where that is not known nothing is drawn for it, and the timeline says so.
        public let count: Observed<Int>

        /// Makes a stretch.
        public init(start: Date, end: Date, count: Observed<Int>) {
            self.start = start
            self.end = end
            self.count = count
        }
    }

    // MARK: Network

    /// The Network lane: how much went on and what stood out, or why that is not known.
    public enum Network: Sendable, Hashable {
        /// What went on in slices of the span and which measure they count by, what was new, held or stopped, and the
        /// services in words ("14 services, 2 new"), or `nil` where nothing says how many.
        case seen([Bar], of: Measure, marks: [Mark], total: String?) // swiftlint:disable:this identifier_name
        /// Connections could not be watched, with the reason in words.
        case notWatched(String)
    }

    /// What every slice of a Network lane counts. The words under the timeline say which.
    public enum Measure: Sendable, Hashable, CaseIterable {
        /// How much data moved, both ways together, in bytes.
        case data
        /// How many connections Sight saw, where nothing says how much data they carried.
        case connections
    }

    /// A slice of time and how much went on in it, by the lane's measure.
    public struct Bar: Sendable, Hashable {
        /// When the slice starts.
        public let start: Date
        /// When it ends.
        public let end: Date
        /// How much: bytes, or connections.
        public let amount: Amount

        /// Makes a slice.
        public init(start: Date, end: Date, amount: Amount) {
            self.start = start
            self.end = end
            self.amount = amount
        }
    }

    /// Something that stood out: a first contact, a hold or a stop.
    public struct Mark: Sendable, Hashable {
        /// Which of the three, which picks the glyph, the color and the word.
        public let notice: ActivityLine.Notice
        /// When it happened.
        public let time: Date
        /// What happened, for VoiceOver: a sentence in its plain reading. The mark on screen shows only its word.
        public let spoken: String

        /// Makes a mark.
        public init(notice: ActivityLine.Notice, time: Date, spoken: String) {
            self.notice = notice
            self.time = time
            self.spoken = spoken
        }
    }

    // MARK: Files

    /// The Files lane: the sensitive files read, or the words for when files are not watched.
    public enum Files: Sendable, Hashable {
        /// The reads, and how many in words ("1 sensitive read"), or `nil` where nothing says how many.
        case seen([Read], total: String?)
        /// Files are not watched: a line under the timeline in place of the lane.
        case notWatched(String)
    }

    /// A sensitive file that was read.
    public struct Read: Sendable, Hashable {
        /// When it was read.
        public let time: Date
        /// What was read: "Read your AWS credentials file".
        public let words: AgentWords

        /// Makes a read.
        public init(time: Date, words: AgentWords) {
            self.time = time
            self.words = words
        }
    }
}

public extension AgentSessionTimeline.Bar {
    /// How much by the lane's measure, and how sure the figure is.
    enum Amount: Sendable, Hashable {
        /// So many bytes or connections.
        case exact(Int64)
        /// So many or more: some are missing. The bar is drawn to what is known, and the timeline says "at least".
        case atLeast(Int64)
        /// No count is known. Nothing is drawn, not even the line the bars stand on, and the timeline says so.
        case notKnown

        /// The count known, or `nil` where none is. A negative one cannot be right, so it is not known.
        var known: Int64? {
            switch self {
            case let .exact(count), let .atLeast(count): count < 0 ? nil : count
            case .notKnown: nil
            }
        }

        /// Whether the count known is only the least there was.
        var isLowerBound: Bool {
            switch self {
            case .atLeast: true
            case .exact, .notKnown: false
            }
        }
    }
}

extension AgentSessionTimeline.Mark: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        "<mark>"
    }

    /// A placeholder. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a page does not print its words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
