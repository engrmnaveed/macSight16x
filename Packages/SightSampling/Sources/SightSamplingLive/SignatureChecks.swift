// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore
import SightSampling
import Synchronization

/// The deadline counts uptime. A sleeping Mac spends none of a check's time.
protocol SigningClock: Sendable {
    var now: DispatchTime { get }
    func alarm(at deadline: DispatchTime, fire: @escaping @Sendable () -> Void) -> @Sendable () -> Void
}

struct SigningUptime: SigningClock {
    var now: DispatchTime {
        .now()
    }

    func alarm(at deadline: DispatchTime, fire: @escaping @Sendable () -> Void) -> @Sendable () -> Void {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.setEventHandler { [weak timer] in
            // Dispatch may fire early.
            if DispatchTime.now() < deadline {
                timer?.schedule(deadline: deadline)
            } else {
                fire()
            }
        }
        timer.schedule(deadline: deadline)
        timer.resume()
        return { timer.cancel() }
    }
}

/// One check at a time across running programs and apps on disk, apart from calls left behind. Each turn runs on
/// a free worker. Only a turn that still has its answer to give can pass the turn on, exactly once.
final class SignatureChecks: Sendable {
    static let shared = SignatureChecks(clock: SigningUptime())

    /// A normal check takes about a millisecond. Leave room even for cold files on a busy disk.
    static let limit = DispatchTimeInterval.seconds(10)

    /// Two calls can be left behind and a third still make progress. Never tie up more than three threads.
    static let capacity = 3

    enum Program: Hashable, Sendable {
        case process(ObservedString)
        case app([UInt8])
    }

    struct Read<Value: Sendable>: Sendable {
        let program: Program
        let work: @Sendable () -> Value
        /// No value when the check was left behind or a check of this program is still out.
        let answer: @Sendable (Value?) -> Void
        let returnedLate: @Sendable () -> Void
    }

    private struct Turn: Sendable {
        let start: @Sendable () -> Void
        /// An app keeps its place without a signature. A signing queue waits with its latest plan instead.
        let ifFull: (@Sendable () -> Void)?
    }

    private struct State {
        var busy = false
        var waiting: [Turn] = []
        var out: Set<Program> = []
        var lateApps = 0
    }

    private let clock: any SigningClock
    private let state = Mutex(State())
    private static let workers = DispatchQueue(
        label: SightProduct.bundleIdentifierPrefix + ".sampling.signing", qos: .utility, attributes: .concurrent
    )
    private let dispatch: @Sendable (@escaping @Sendable () -> Void) -> Void

    init(
        clock: any SigningClock,
        dispatch: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void = { workers.async(execute: $0) }
    ) {
        self.clock = clock
        self.dispatch = dispatch
    }

    var leftBehind: Set<Program> {
        state.withLock { $0.out }
    }

    /// App answers that came too late, counted without any information about the apps themselves.
    var lateApps: Int {
        state.withLock { $0.lateApps }
    }

    func noteLateApp() {
        state.withLock { $0.lateApps += 1 }
    }

    /// Pick the program only when its turn comes. A look can still replace a plan or forget a process meanwhile.
    func schedule(
        ifFull: (@Sendable () -> Void)? = nil,
        next: @escaping @Sendable () -> Read<some Sendable>?
    ) {
        let turn = Turn(start: { [self] in
            guard let read = next() else {
                passTurn()
                return
            }
            run(read)
        }, ifFull: ifFull)
        state.withLock { $0.waiting.append(turn) }
        startIfReady()
    }

    private func startIfReady() {
        var refused: [@Sendable () -> Void] = []
        let turn = state.withLock { state -> Turn? in
            guard !state.busy, !state.waiting.isEmpty else { return nil }
            guard state.out.count < Self.capacity else {
                refused = state.waiting.compactMap(\.ifFull)
                state.waiting.removeAll { $0.ifFull != nil }
                return nil
            }
            state.busy = true
            return state.waiting.removeFirst()
        }
        for refuse in refused {
            refuse()
        }
        if let turn {
            dispatch(turn.start)
        }
    }

    private func passTurn() {
        state.withLock { $0.busy = false }
        startIfReady()
    }

    private func run(_ read: Read<some Sendable>) {
        guard !leftBehind.contains(read.program) else {
            read.answer(nil)
            passTurn()
            return
        }
        let deadline = clock.now + Self.limit
        let answered = Mutex(false)
        let cancel = clock.alarm(at: deadline) { [self] in
            let expired = answered.withLock { done in
                guard !done else { return false }
                done = true
                state.withLock { _ = $0.out.insert(read.program) }
                return true
            }
            if expired {
                read.answer(nil)
                passTurn()
            }
        }
        let result = read.work()
        let onTime = clock.now < deadline
        let first = answered.withLock { done in
            defer { done = true }
            return !done
        }
        cancel()
        if first {
            // A late timer does not buy a late answer any more time.
            if !onTime {
                read.returnedLate()
            }
            read.answer(onTime ? result : nil)
            passTurn()
        } else {
            state.withLock { _ = $0.out.remove(read.program) }
            read.returnedLate()
            startIfReady()
        }
    }
}
