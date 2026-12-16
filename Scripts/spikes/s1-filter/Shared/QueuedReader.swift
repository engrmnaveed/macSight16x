// SPDX-License-Identifier: Apache-2.0

import Darwin
import Synchronization

// The background reader (rulings G3, K2, K3): the one place the filter reads a process. Off the hot path, on the
// filter's work queue, it takes the queue of processes the flow-time cache did not know: every `readerIntervalMs`
// milliseconds, from a timer made and started once when the filter starts, and at the start of the pass once a second.
// A confirmed answer goes into the flow-time cache, so that the process's next flow is answered at flow time, and into
// the background pass's cache, from which the pass puts the flows already recorded in their bucket.
//
// One rule, for every read: the process's start (`proc_pidinfo`, which also gives its short name's class), its path
// with `proc_pidpath` into the filter's one path buffer, then its start again. The same start on both sides confirms
// the answer, and only a confirmed answer is cached. A first start read that finds no process (`ESRCH`) means the
// process has gone, and its path is not read at all, since whatever holds the pid by then is another process. A
// changed start means the pid changed hands; a start that could not be read on both sides leaves the answer
// unconfirmed. Neither is cached, and no failure is.
//
// Two windows stay open, and the README states them as limits. A process that runs a new program (exec) between its
// flow and the path read keeps its pid and its start, so the new program's class is cached under the old pid version.
// And a pid of either token that ended and was given to a new process between the flow and the reader's first start
// read gives the new process's class, under the old pid version: nothing is read at flow time to tell them apart.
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
    /// The process was identified by an earlier entry by the time its turn came: not read.
    case alreadyKnown
    /// An earlier entry for the same process was read and gave no answer: not read again.
    case alreadySettled
    /// The path was read and the start was the same on both sides: cached. With the program's name for a path in the
    /// bucket whose programs are named (`ProgramNames`).
    case identified(PathClass, program: ProgramName? = nil)
    /// The path was read, but the start could not be read on both sides: not cached.
    case notConfirmed
    /// The start changed across the read: the pid changed hands. Not cached.
    case replaced
    /// The process had gone (`ESRCH`): the first start read found no process, or the path read did. Not cached.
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
    /// From the beginning of the flow's `handleNewFlow` to the moment the reader turns to its entry, for every entry it
    /// takes, gone ones included: for an entry it reads, that is just before its first start read.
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

    /// Notes that the reader has turned to an entry: the time from its flow. Every entry taken passes here once.
    mutating func noteTaken(_ entry: QueuedProcess, reader: some ProcessReading) {
        flowToReadNs.record(elapsed(from: entry.queuedAt, to: reader.nanoseconds()))
    }

    /// Reads one entry's process by the rule above, into `bytes`, the filter's one path buffer, and counts what it gave
    /// under the short name's class from the first start read. Not for a process the background cache knows or one
    /// that has settled: the caller looks first (`IdentificationState`).
    mutating func read(
        _ entry: QueuedProcess,
        into bytes: UnsafeMutableBufferPointer<UInt8>,
        reader: some ProcessReading
    ) -> QueuedOutcome {
        let first = reader.startAndName(of: entry.process.pid)
        let outcome = read(entry.process.pid, before: first.start, into: bytes, reader: reader)
        count(outcome, name: first.name)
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
        _ pid: Int32,
        before: ProcessRead,
        into bytes: UnsafeMutableBufferPointer<UInt8>,
        reader: some ProcessReading
    ) -> QueuedOutcome {
        // A first start read that found no process: whatever holds the pid now is another process.
        if case .failed(errno: ESRCH) = before {
            return .gone
        }
        let began = reader.nanoseconds()
        let path = reader.pathClass(of: pid, into: bytes)
        pathReadNs.record(elapsed(from: began, to: reader.nanoseconds()))
        switch path {
        case let .failed(errno: code):
            switch code {
            case ESRCH: return .gone
            case EPERM: return .denied
            default: return .otherError(errno: code)
            }
        case let .classified(found, program):
            guard case let .read(first) = before, case let .read(second) = reader.startAndName(of: pid).start else {
                return .notConfirmed
            }
            return first.sameStart(as: second) ? .identified(found, program: program) : .replaced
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
        stats.emptyRuns &+= entries == 0 ? 1 : 0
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
/// the hot path takes `state` alone, and the work here never holds `state` across a system call.
enum BackgroundWork {
    /// How often the reader's timer fires, in milliseconds (ruling K2): one constant, given to the timer at start and
    /// written into every report (`QueuedReadStats.timerIntervalMs`).
    static let readerIntervalMs = 10

    /// The reader's run, on its timer: takes the hot path's queue for its empty one (one swap under the `state` lock),
    /// then reads it.
    static func readQueued(
        state: borrowing Mutex<FilterState>,
        identification: borrowing Mutex<IdentificationState>,
        buffer: borrowing Mutex<PathBuffer>,
        reader: some ProcessReading
    ) {
        identification.withLock { identifying in
            state.withLock { $0.hot.takeQueue(into: &identifying.reads.spare) }
            read(&identifying, state: state, buffer: buffer, reader: reader)
        }
    }

    /// The pass once a second. Takes the batch and the queue together, under one `state` lock: a flow's process is
    /// queued before its record goes into the batch, so every process queued for a flow of the batch taken is in the
    /// queue taken, or was read before. Then the reader's run on that queue, then the batch, each flow put in a bucket
    /// from the reader's answers (`IdentificationState.identifySpare`), with no read of its own.
    static func pass(
        state: borrowing Mutex<FilterState>,
        identification: borrowing Mutex<IdentificationState>,
        buffer: borrowing Mutex<PathBuffer>,
        reader: some ProcessReading
    ) {
        identification.withLock { identifying in
            state.withLock { state in
                swap(&state.batch, &identifying.spare)
                state.hot.takeQueue(into: &identifying.reads.spare)
            }
            read(&identifying, state: state, buffer: buffer, reader: reader)
            identifying.identifySpare()
        }
    }

    /// Reads each entry of the reader's queue into the one path buffer, with the `state` lock free, and takes that lock
    /// again, briefly, to cache each confirmed answer at once.
    private static func read(
        _ identifying: inout IdentificationState,
        state: borrowing Mutex<FilterState>,
        buffer: borrowing Mutex<PathBuffer>,
        reader: some ProcessReading
    ) {
        buffer.withLock { buffer in
            buffer.lend { bytes in
                identifying.readQueued(into: bytes, reader: reader) { process, found in
                    state.withLock { $0.hot.learn(process, found) }
                }
            }
        }
    }
}
