// SPDX-License-Identifier: Apache-2.0

import Synchronization

/// What one source may ask of the sampler that reads it, between reads.
///
/// The sampler hands a source one of these at the start of every run, through `MetricSource.connect(_:)`. Any thread
/// may call it, and a call returns at once: it only leaves a note for the sampler. Calls made before the sampler has
/// acted count as one. Once the run has ended a call does nothing, and the next run hands the source a new value.
/// Keeping one does not keep the sampler alive.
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
        line.noteCapabilitiesChanged(of: source)
    }
}

/// The requests the sources of one run have made and the sampler has not acted on yet.
///
/// It holds no reference to the sampler. The sampler reads `arrivals` while it runs and closes the line when the
/// run ends, after which every call does nothing.
final class SourceRequestLine: Sendable {
    private struct State {
        var isOpen = true
        var capabilitiesChanged: Set<MetricSourceID> = []
    }

    private let state = Mutex(State())
    private let arrival: AsyncStream<Void>.Continuation

    /// Yields when a request arrives while none is waiting. However many requests come before the sampler acts,
    /// at most one arrival waits.
    let arrivals: AsyncStream<Void>

    init() {
        (arrivals, arrival) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    }

    /// Notes that a source's capabilities changed. A note already waiting for that source is not doubled.
    func noteCapabilitiesChanged(of source: MetricSourceID) {
        let isFirst = state.withLock { state in
            guard state.isOpen else { return false }
            let wasEmpty = state.capabilitiesChanged.isEmpty
            state.capabilitiesChanged.insert(source)
            return wasEmpty
        }
        if isFirst {
            arrival.yield()
        }
    }

    /// Takes the sources whose capabilities changed since the last call.
    func takeCapabilitiesChanged() -> Set<MetricSourceID> {
        state.withLock { state in
            let taken = state.capabilitiesChanged
            state.capabilitiesChanged = []
            return taken
        }
    }

    /// Ends the line: nothing is waiting any more, and every later call does nothing.
    func close() {
        state.withLock { state in
            state.isOpen = false
            state.capabilitiesChanged = []
        }
        arrival.finish()
    }
}
