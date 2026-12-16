// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// What the status sentence at the top of Glance and of the Now view is chosen from (copy guide §4), as the caller
/// knows it at one moment: the state of network protection, what waits for the person, what was stopped, whether
/// agents are paused, who keeps the Mac busy, how many agents are working, whether the Mac is offline, and whether
/// anything could have been missed.
///
/// Every fact is the caller's; the sentence never reads a clock or a sampler itself, so the same facts give the same
/// sentence. A count that is not known is `Observed`, never 0. It is not `Codable`: it is made again at each moment.
public struct StatusFacts: Sendable, Equatable {
    /// The state of network protection.
    public enum Protection: Sendable, Equatable {
        /// Network visibility is not turned on yet: Sight shows vitals only (A5).
        case notTurnedOn
        /// The person turned protection off (A6b).
        case off
        /// Network protection stopped when no one asked it to, at this time (C6).
        case failed(since: Date)
        /// Network protection is running.
        case running
    }

    /// Connections held and waiting for the person (A4, B2).
    public struct Holds: Sendable, Equatable {
        /// How many things need the person now: at least one.
        public let count: Int

        /// The actor of the hold the person sees first.
        public let first: Subject

        /// Makes the holds, or refuses a count below one.
        public init(count: Int, first: Subject) throws(InputRefusal) {
            guard count >= 1 else { throw .emptyCount }
            self.count = count
            self.first = first
        }
    }

    /// The latest connections Sight stopped, all of one actor (A1, copy guide §4 Stopped).
    public struct Stops: Sendable, Equatable {
        /// How many: at least one.
        public let count: Int

        /// Whose connections they were.
        public let actor: Subject

        /// When the last of them was stopped.
        public let time: Date

        /// Makes the stops, or refuses a count below one.
        public init(count: Int, actor: Subject, time: Date) throws(InputRefusal) {
            guard count >= 1 else { throw .emptyCount }
            self.count = count
            self.actor = actor
            self.time = time
        }
    }

    /// The Mac is under high load (A1, Busy), and the actor that uses the most of the CPU in use.
    public struct Busy: Sendable, Equatable {
        /// The actor that uses the most.
        public let actor: Subject

        /// Its share of the CPU in use over the last minute, from 0 to 1 (M2-15).
        public let shareOfCPUInUse: Double

        /// Makes the facts of a busy Mac, or refuses a share that is not a number from 0 to 1.
        public init(actor: Subject, shareOfCPUInUse: Double) throws(InputRefusal) {
            guard shareOfCPUInUse.isFinite, (0 ... 1).contains(shareOfCPUInUse) else { throw .shareOutOfRange }
            self.actor = actor
            self.shareOfCPUInUse = shareOfCPUInUse
        }
    }

    /// The state of network protection.
    public let protection: Protection

    /// Connections waiting for the person, or `nil` for none.
    public let holds: Holds?

    /// The latest connections Sight stopped, or `nil` for none.
    public let latestStop: Stops?

    /// Whether the person paused agents.
    public let agentsPaused: Bool

    /// How many things wait in review.
    public let toReview: Int

    /// Who keeps the Mac busy, or `nil` when it is not under high load.
    public let busy: Busy?

    /// How many agents are working (copy guide §8: agents, not bots).
    public let agentsWorking: Observed<Int>

    /// Whether the Mac has a network path, or `nil` for no current reading (`GlanceStatusText.detail(connectivity:)`).
    public let connectivity: NetworkConnectivity?

    /// When the newest thing worth a look happened (new, held or stopped), or `nil` for none.
    public let newestNotable: Date?

    /// The stretches in which a stream could not observe.
    public let gaps: [StreamGap]

    /// How far each stream has been read, and the time it is now.
    public let watermark: Watermark

    /// Makes the facts, or refuses a count below zero.
    public init(
        protection: Protection,
        holds: Holds?,
        latestStop: Stops?,
        agentsPaused: Bool,
        toReview: Int,
        busy: Busy?,
        agentsWorking: Observed<Int>,
        connectivity: NetworkConnectivity?,
        newestNotable: Date?,
        gaps: [StreamGap],
        watermark: Watermark
    ) throws(InputRefusal) {
        guard toReview >= 0 else { throw .negativeCount }
        if case let .known(count) = agentsWorking, count < 0 {
            throw .negativeCount
        }
        self.protection = protection
        self.holds = holds
        self.latestStop = latestStop
        self.agentsPaused = agentsPaused
        self.toReview = toReview
        self.busy = busy
        self.agentsWorking = agentsWorking
        self.connectivity = connectivity
        self.newestNotable = newestNotable
        self.gaps = gaps
        self.watermark = watermark
    }
}

extension StatusFacts: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<status facts>"
}

extension StatusFacts.Holds: PlaceholderPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<holds>"
}

extension StatusFacts.Stops: PlaceholderPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<stops>"
}

extension StatusFacts.Busy: PlaceholderPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<busy>"
}
