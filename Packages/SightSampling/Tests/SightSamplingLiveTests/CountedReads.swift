// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightCore
import SightSampling
@testable import SightSamplingLive
import Synchronization

/// How many reads the fork watch's rounds made through each seam, and the thread CPU time they took, in nanoseconds.
struct ReadCounts {
    var processReads = 0
    var gone = 0
    var listings = 0
    var socketReads = 0
    var watchStarts = 0
    var processNanos: UInt64 = 0
    var listingNanos: UInt64 = 0
    var socketNanos: UInt64 = 0
    var watchNanos: UInt64 = 0
    var roundReadNanos: UInt64 = 0

    /// The thread CPU time each kind of read took on average, and a round's reads in all, in microseconds.
    var timings: String {
        func each(_ nanos: UInt64, _ count: Int) -> Double {
            count == 0 ? 0 : Double(nanos) / Double(count) / 1000
        }
        return String(
            format: "process read %.1f µs, listing %.1f µs, socket read %.1f µs, watch start %.1f µs; "
                + "the rounds' reads %.3f s in all",
            each(processNanos, processReads), each(listingNanos, listings), each(socketNanos, socketReads),
            each(watchNanos, watchStarts), Double(roundReadNanos) / 1e9
        )
    }
}

/// The thread CPU time `work` takes, in nanoseconds, with what it returns.
func threadTime<Value>(_ work: () -> Value) -> (Value, UInt64) {
    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    let value = work()
    return (value, clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
}

/// Counts the reads made while a round's reads run. A look never runs during a round, so a read made while the mark is
/// set is a round's.
final class ReadTally: Sendable {
    private let state = Mutex((counts: ReadCounts(), inRound: false, watch: LiveForkWatch?.none, events: 0))

    var counts: ReadCounts {
        state.withLock(\.counts)
    }

    /// How many events the watch's handler took since the last reset.
    var events: Int {
        state.withLock { ($0.watch?.eventsHandled ?? 0) - $0.events }
    }

    /// Follows the events of this watch.
    func follow(_ watch: LiveForkWatch) {
        state.withLock { $0.watch = watch }
    }

    func reset() {
        state.withLock { state in
            state.counts = ReadCounts()
            state.events = state.watch?.eventsHandled ?? 0
        }
    }

    func mark(_ inRound: Bool) {
        state.withLock { $0.inRound = inRound }
    }

    func note(_ change: (inout ReadCounts) -> Void) {
        state.withLock { state in
            if state.inRound {
                change(&state.counts)
            }
        }
    }
}

/// A round's read queue that marks the time its reads run, and times them.
struct MarkedQueue: SamplingReadQueue {
    let base: any SamplingReadQueue
    let tally: ReadTally

    func perform<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await base.perform { [tally] in
            tally.mark(true)
            let (value, nanos) = threadTime(work)
            tally.note { $0.roundReadNanos += nanos }
            tally.mark(false)
            return value
        }
    }
}

/// A process reader that counts a round's reads of one process and of a process's children.
struct CountedProcesses: ProcessReader {
    let base: any ProcessReader
    let tally: ReadTally

    func readProcessList() -> Result<ProcessList, ReadFailure> {
        base.readProcessList()
    }

    func scanProcesses(comparedWith baseline: ProcessBaseline?) -> Result<ProcessScan, ReadFailure> {
        base.scanProcesses(comparedWith: baseline)
    }

    func readProcess(_ pid: Int32) -> ProcessReading {
        let (reading, nanos) = threadTime { base.readProcess(pid) }
        let gone = if case .failure(.gone) = reading.facts {
            true
        } else {
            false
        }
        tally.note {
            $0.processReads += 1
            $0.gone += gone ? 1 : 0
            $0.processNanos += nanos
        }
        return reading
    }

    func readChildren(of process: ProcessKey) -> Result<[Int32], ReadFailure> {
        let (children, nanos) = threadTime { base.readChildren(of: process) }
        tally.note {
            $0.listings += 1
            $0.listingNanos += nanos
        }
        return children
    }
}

/// A socket reader that counts a round's reads of a process's sockets.
struct CountedSockets: SocketReader {
    let base: any SocketReader
    let tally: ReadTally

    func readSockets(of process: ProcessKey, limit: Int) -> SocketsRead {
        let (read, nanos) = threadTime { base.readSockets(of: process, limit: limit) }
        tally.note {
            $0.socketReads += 1
            $0.socketNanos += nanos
        }
        return read
    }
}

/// A fork watch that counts the watches a round starts.
struct CountedWatch: ForkWatch {
    let base: LiveForkWatch
    let tally: ReadTally

    init(base: LiveForkWatch, tally: ReadTally) {
        self.base = base
        self.tally = tally
        tally.follow(base)
    }

    func watch(_ process: ProcessKey, waitingAtMost wait: Duration) -> WatchStart {
        let (result, nanos) = threadTime { base.watch(process, waitingAtMost: wait) }
        tally.note {
            $0.watchStarts += 1
            $0.watchNanos += nanos
        }
        return result
    }

    func stopWatching(_ process: ProcessKey) {
        base.stopWatching(process)
    }

    func takeNotices() -> ForkNotices {
        base.takeNotices()
    }

    func setWake(_ wake: @escaping @Sendable () -> Void) {
        base.setWake(wake)
    }
}
