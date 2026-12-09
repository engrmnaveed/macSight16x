// SPDX-License-Identifier: Apache-2.0

import Synchronization

/// What one source may ask of the sampler that reads it, between reads.
///
/// The sampler hands a source one of these at the start of every run, through `MetricSource.connect(_:)`. Any thread
/// may call it, a notification handler included, and a call returns at once: it only leaves a note for the sampler,
/// under a lock, and allocates nothing that grows. Calls made before the sampler has acted count as one, and however
/// many come, they wake the sampler at most once a second. Once the run has ended a call does nothing, and the next
/// run hands the source a new value. Keeping one does not keep the sampler alive.
public struct SourceRequests: Sendable {
    private let source: MetricSourceID
    private let line: SourceRequestLine

    init(of source: MetricSourceID, on line: SourceRequestLine) {
        self.source = source
        self.line = line
    }

    /// Says that what this source can tell has changed, so the sampler asks for its capabilities again: a key that
    /// was missing has appeared, or the hardware it reads has come or gone.
    public func capabilitiesChanged() {
        line.note(.capabilitiesChanged, of: source)
    }

    /// Says that the source's facts have changed, so the sampler reads them again: a volume, a drive or an interface
    /// came or went, an interface went up or down, or an adapter was connected or disconnected. Does nothing while
    /// the source is not read.
    public func factsChanged() {
        line.note(.factsChanged, of: source)
    }

    /// Asks for one read outside the source's own schedule, because something it watches has changed: the read is
    /// made at the next whole second of the run, or as soon after as the source has not been read in that second.
    /// Does nothing while the source is not read, because it is unavailable or nobody watches a source whose rule
    /// reads it only then.
    public func readSoon() {
        line.note(.readSoon, of: source)
    }

    /// Asks for one read at the next whole second and says that the source's facts may have changed, as one note:
    /// the sampler takes both in the same pass, never one without the other. For a watcher whose event may change
    /// what a read sees and the facts both.
    func readSoonWithFacts() {
        line.note([.readSoon, .factsChanged], of: source)
    }
}

/// The requests the sources of one run have made and the sampler has not taken yet.
///
/// It holds no reference to the sampler. The sampler reads `arrivals` while it runs and closes the line when the
/// run ends, after which every call does nothing. The line is armed while nothing waits: the first note then yields
/// an arrival and disarms it. It stays quiet until the sampler arms it again, which the sampler does only once it
/// has found the line empty, so a storm of notes yields one arrival and is then taken once a second.
final class SourceRequestLine: Sendable {
    /// What a source can ask for: one request, or several noted together.
    struct Requests: OptionSet, Sendable {
        let rawValue: UInt8

        static let capabilitiesChanged = Requests(rawValue: 1 << 0)
        static let readSoon = Requests(rawValue: 1 << 1)
        static let factsChanged = Requests(rawValue: 1 << 2)
    }

    /// What the sources have asked for since the sampler last took the notes.
    struct Notes: Sendable, Equatable {
        var capabilitiesChanged: Set<MetricSourceID> = []
        var readSoon: Set<MetricSourceID> = []
        var factsChanged: Set<MetricSourceID> = []

        var isEmpty: Bool {
            capabilitiesChanged.isEmpty && readSoon.isEmpty && factsChanged.isEmpty
        }
    }

    private struct State {
        var isOpen = true
        var isArmed = true
        var notes = Notes()
    }

    private let state = Mutex(State())
    private let arrival: AsyncStream<Void>.Continuation

    /// Yields when a note arrives while the line is armed. However many notes come, at most one arrival waits.
    let arrivals: AsyncStream<Void>

    init() {
        (arrivals, arrival) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    }

    /// Notes a source's requests, all under one lock, so that a take finds all of them or none. A note already
    /// waiting for that source is not doubled.
    func note(_ requests: Requests, of source: MetricSourceID) {
        let signals = state.withLock { state in
            guard state.isOpen, !requests.isEmpty else { return false }
            if requests.contains(.capabilitiesChanged) {
                state.notes.capabilitiesChanged.insert(source)
            }
            if requests.contains(.readSoon) {
                state.notes.readSoon.insert(source)
            }
            if requests.contains(.factsChanged) {
                state.notes.factsChanged.insert(source)
            }
            guard state.isArmed else { return false }
            state.isArmed = false
            return true
        }
        if signals {
            arrival.yield()
        }
    }

    /// Takes the notes made since the last call.
    func take() -> Notes {
        state.withLock { state in
            let taken = state.notes
            state.notes = Notes()
            return taken
        }
    }

    /// Lets the next note yield an arrival. If notes came since the last take, it yields one at once instead.
    func arm() {
        let signals = state.withLock { state in
            guard state.isOpen else { return false }
            guard state.notes.isEmpty else { return true }
            state.isArmed = true
            return false
        }
        if signals {
            arrival.yield()
        }
    }

    /// Ends the line: nothing is waiting any more, and every later call does nothing.
    func close() {
        state.withLock { state in
            state.isOpen = false
            state.notes = Notes()
        }
        arrival.finish()
    }
}
