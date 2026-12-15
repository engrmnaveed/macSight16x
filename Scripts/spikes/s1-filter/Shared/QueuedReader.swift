// SPDX-License-Identifier: Apache-2.0

import Darwin
import Synchronization

// The background reader (ruling G3). Off the hot path, on the filter's work queue, it reads the path of each process
// the flow-time cache did not know: as soon as `handleNewFlow` wakes it (`ReaderWake`), and again on the pass once a
// second, before that pass takes its batch. A confirmed answer goes into the flow-time cache, so that the process's
// next flow is answered at flow time, and into the background pass's cache, so that the pass puts the flows already
// recorded in their bucket without reading again.
//
// One read: the process's start (the one read at flow time for the app token's process; read here for the process
// token's), its path with `proc_pidpath` into the filter's one path buffer, then its start again. The same start on
// both sides confirms the answer, and only a confirmed answer is cached. A changed start means the pid changed hands.
// A start that could not be read on both sides leaves the answer unconfirmed: counted, not cached. A start that found
// no process (`ESRCH`) means the process had gone, and its path is not read at all, since whatever holds the pid by
// then is another process (finding 2). A failure is never cached.
//
// Two windows stay open, and the README states them as limits. A process that runs a new program (exec) between its
// flow and the path read keeps its pid and its start, so the new program's class is cached under the old pid version.
// And the process token's process, whose start is first read here, may already be a new process at a reused pid.
// `proc_pidpath_audittoken` (<libproc.h>) would close both, since the kernel compares the token's pid version, but it
// takes the whole audit token, which the filter does not keep: the one place that makes a token value is the audited
// block in `AuditTokens.read`, which keeps only the pid and the pid version, and the guard check refuses a new one.

/// The one buffer paths are read into (ruling C2): made once, when the filter starts, and lent to every read of the
/// background reader, which alone uses it. It cannot be copied, so lending it never copies its bytes.
struct PathBuffer: ~Copyable, Sendable {
    private var bytes: [UInt8]

    /// A buffer of `capacity` bytes. The filter's holds `ProcessReader.pathCapacity`, the most `proc_pidpath` writes.
    init(capacity: Int = ProcessReader.pathCapacity) {
        bytes = Array(repeating: 0, count: max(1, capacity))
    }

    var capacity: Int {
        bytes.count
    }

    /// Lends the buffer's bytes to `body`, which may write anywhere in them and must not keep them.
    mutating func lend<Result>(_ body: (UnsafeMutableBufferPointer<UInt8>) -> Result) -> Result {
        bytes.withUnsafeMutableBufferPointer { body($0) }
    }
}

/// What became of one entry of the queue.
enum QueuedOutcome: Sendable, Equatable {
    /// The process was identified by the time its turn came, by an earlier entry or the pass once a second: not read.
    case alreadyKnown
    /// An earlier entry for the same process was read and gave no answer: not read again.
    case alreadySettled
    /// The path was read and the start was the same on both sides: cached.
    case identified(PathClass)
    /// The path was read, but the start could not be read on both sides: not cached.
    case notConfirmed
    /// The start changed across the read: the pid changed hands. Not cached.
    case replaced
    /// The process had gone (`ESRCH`), before the path read or during it. Not cached.
    case gone
    /// The path read was refused (`EPERM`). Not cached.
    case denied
    /// The path read failed with another error. Not cached.
    case otherError(errno: Int32)
}

/// The background reader's state, inside `IdentificationState`, behind its lock: the empty queue it swaps for the hot
/// path's full one, its counts and histograms, and the processes it read with no answer.
struct QueuedReader {
    /// The queue the reader works on: empty between runs, swapped with the hot path's.
    var spare: ProcessQueue
    private(set) var stats = QueuedReadStats()
    /// `proc_pidpath` alone, for every path read, failed ones too.
    private(set) var pathReadNs = Log2Histogram()
    /// From the beginning of the flow's `handleNewFlow` to the beginning of the path read: how long a process the
    /// cache did not know waited to be read.
    private(set) var flowToReadNs = Log2Histogram()
    /// Processes read with no answer, so that a later entry for one is neither read nor counted again. In memory only;
    /// the oldest goes first when it is full.
    private var settled: RingCache<TokenFacts, Bool>

    init(queueCapacity: Int = ProcessQueue.filterCapacity, settledCapacity: Int = 512) {
        spare = ProcessQueue(capacity: queueCapacity)
        settled = RingCache(capacity: settledCapacity)
    }

    /// Whether a process was read before with no answer.
    func hasSettled(_ process: TokenFacts) -> Bool {
        settled.value(for: process) != nil
    }

    /// Reads one entry's process, into `bytes`, the filter's one path buffer, and counts what it gave. Not for a
    /// process the background cache knows or one that has settled: the caller looks first (`IdentificationState`).
    mutating func read(
        _ entry: QueuedProcess,
        into bytes: UnsafeMutableBufferPointer<UInt8>,
        reader: some FlowTimeReading
    ) -> QueuedOutcome {
        var name = entry.name
        let before: ProcessRead
        if let atFlowTime = entry.startAtFlowTime {
            before = atFlowTime
        } else {
            let read = reader.startAndName(of: entry.process.pid)
            before = read.start
            name = read.name
        }
        let outcome = read(entry, before: before, into: bytes, reader: reader)
        count(outcome, name: name)
        switch outcome {
        case .identified, .alreadyKnown, .alreadySettled:
            break
        case .notConfirmed, .replaced, .gone, .denied, .otherError:
            if !hasSettled(entry.process) {
                _ = settled.insert(entry.process, true)
            }
        }
        return outcome
    }

    private mutating func read(
        _ entry: QueuedProcess,
        before: ProcessRead,
        into bytes: UnsafeMutableBufferPointer<UInt8>,
        reader: some FlowTimeReading
    ) -> QueuedOutcome {
        // A start read that found no process: whatever holds the pid now is another process.
        if case .failed(errno: ESRCH) = before {
            return .gone
        }
        let began = reader.nanoseconds()
        flowToReadNs.record(elapsed(from: entry.queuedAt, to: began))
        let path = reader.pathClass(of: entry.process.pid, into: bytes)
        pathReadNs.record(elapsed(from: began, to: reader.nanoseconds()))
        switch path {
        case let .failed(errno: code):
            switch code {
            case ESRCH: return .gone
            case EPERM: return .denied
            default: return .otherError(errno: code)
            }
        case let .classified(found):
            guard case let .read(first) = before, case let .read(second) = reader.start(of: entry.process.pid) else {
                return .notConfirmed
            }
            return first.sameStart(as: second) ? .identified(found) : .replaced
        }
    }

    /// Counts an entry's outcome under its short name's class.
    mutating func count(_ outcome: QueuedOutcome, name: ShortName) {
        stats.byName[name.index].add(outcome)
        if case let .otherError(errno: code) = outcome {
            stats.otherLastErrno = Int64(code)
        }
    }

    /// Notes one run over a queue of `entries`.
    mutating func countRun(entries: Int) {
        stats.runs &+= 1
        stats.taken &+= UInt64(entries)
        stats.largestRun = max(stats.largestRun, UInt64(entries))
    }

    /// Sets the counts and histograms back to zero. What it remembers of settled processes stays.
    mutating func resetCounters() {
        stats = QueuedReadStats()
        pathReadNs = Log2Histogram()
        flowToReadNs = Log2Histogram()
    }

    private func elapsed(from start: UInt64, to end: UInt64) -> UInt64 {
        end >= start ? end - start : 0
    }
}

extension ShortNameOutcomes {
    /// Counts one entry's outcome.
    mutating func add(_ outcome: QueuedOutcome) {
        taken &+= 1
        switch outcome {
        case .alreadyKnown: alreadyKnown &+= 1
        case .alreadySettled: alreadySettled &+= 1
        case .identified: identified &+= 1
        case .notConfirmed: notConfirmed &+= 1
        case .replaced: replaced &+= 1
        case .gone: gone &+= 1
        case .denied: denied &+= 1
        case .otherError: otherError &+= 1
        }
    }
}

/// The work off the hot path, with the locks `FilterCore` holds, so that the package's tests run it as the filter does.
/// Both run on the filter's work queue, one at a time. Lock order: `identification`, then the buffer's, then `state`;
/// the hot path takes `state` alone, and `state` is never held across a system call.
enum BackgroundWork {
    /// The reader's run, when `handleNewFlow` wakes it: takes the hot path's queue for its empty one (one swap under
    /// the `state` lock), reads each entry into the one path buffer with no other lock but its own, and takes the
    /// `state` lock again, briefly, to cache each confirmed answer at once.
    static func readQueued(
        state: borrowing Mutex<FilterState>,
        identification: borrowing Mutex<IdentificationState>,
        buffer: borrowing Mutex<PathBuffer>,
        reader: some FlowTimeReading
    ) {
        identification.withLock { identifying in
            state.withLock { $0.hot.takeQueue(into: &identifying.reads.spare) }
            buffer.withLock { buffer in
                buffer.lend { bytes in
                    identifying.readQueued(into: bytes, reader: reader) { process, found in
                        state.withLock { $0.hot.learn(process, found) }
                    }
                }
            }
        }
    }

    /// The pass once a second: the reader's run first, so that what it finds puts the batch's flows in their buckets,
    /// then the batch (`IdentificationState.identifySpare`).
    static func pass(
        state: borrowing Mutex<FilterState>,
        identification: borrowing Mutex<IdentificationState>,
        buffer: borrowing Mutex<PathBuffer>,
        reader: some FlowTimeReading
    ) {
        readQueued(state: state, identification: identification, buffer: buffer, reader: reader)
        identification.withLock { identifying in
            state.withLock { swap(&$0.batch, &identifying.spare) }
            identifying.identifySpare(reader: reader)
        }
    }
}
