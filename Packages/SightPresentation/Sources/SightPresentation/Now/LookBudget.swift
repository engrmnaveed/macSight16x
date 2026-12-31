// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import Synchronization

/// One allowance for the extra book, including dropped reads and reads in a later window.
/// Time and inputs accumulate. Each window reserves its own book and saved source positions.
final class LookBudget: Sendable {
    /// 10 seconds, 80,000 inputs and 24 MiB leave room over the ordinary ten-hour trial
    /// at 2,700 connections an hour (54,014 inputs and 18.3 MiB reserved).
    /// At 100,000 connections in ten hours the lines are unavailable after about four hours.
    static let timeLimit = Duration.seconds(10)
    static let inputLimit = 80000
    static let byteLimit = 24 * 1024 * 1024

    struct Clock: Sendable {
        var now: @Sendable () -> ContinuousClock.Instant = { .now }
        var wait: @Sendable (ContinuousClock.Instant) async -> Void = {
            try? await Task.sleep(until: $0, clock: .continuous)
        }
    }

    let moment: Date?
    private let clock: Clock

    init(_ moment: Date? = nil, clock: Clock = Clock()) {
        self.moment = moment
        self.clock = clock
    }

    /// One reader's rows, ready for publication even if the whole day has yet to answer.
    final class Answer: Sendable {
        let edition: BrowserSessions.Edition
        private let value = Mutex<NowWording.Read?>(nil)

        init(_ browsers: BrowserSessions) {
            edition = browsers.edition
            browsers.watch(self) { reply, _ in reply.rows = nil }
        }

        var rows: NowWording.Read? {
            get { value.withLock { edition.isCurrent ? $0 : nil } }
            set { value.withLock { $0 = edition.isCurrent ? newValue : nil } }
        }
    }

    struct Used {
        var time = Duration.zero
        var inputs = 0
        var bytes = 0
        var source = 0
        var stopped = false
        var running = 0
        var start: ContinuousClock.Instant?
        var books: [ObjectIdentifier?: Book] = [:]
        var ending: Task<Void, Never>?
        var windows: [ObjectIdentifier: Window] = [:]

        var exhausted: Bool {
            stopped || time >= timeLimit || inputs >= inputLimit || bytes + source >= byteLimit
        }

        mutating func check() -> Bool {
            guard exhausted else { return true }
            stopped = true
            if ending == nil {
                let actions = books.values.compactMap(\.revoke)
                let pages = windows.values.map(\.replace)
                ending = Task {
                    for action in actions {
                        await action()
                    }
                    for page in pages {
                        await page()
                    }
                }
            }
            return false
        }
    }

    struct Window: Sendable {
        weak var feed: NowFeed?
        let replace: @MainActor @Sendable () -> Void
    }

    struct Book {
        var bytes = 0
        var source = 0
        var revoke: (@Sendable () async -> Void)?
    }

    private let used = Mutex(Used())

    func watch(_ feed: NowFeed) {
        used.withLock {
            $0.windows = $0.windows.filter { $0.value.feed != nil }
            $0.windows[ObjectIdentifier(feed)] = Window(feed: feed) { [weak self, weak feed] in
                guard let self else { return }
                feed?.replaceLines(for: self)
            }
        }
    }

    func leave(_ feed: NowFeed) -> Bool {
        used.withLock {
            $0.windows[ObjectIdentifier(feed)] = nil
            return !$0.windows.values.contains { $0.feed != nil }
        }
    }

    func register(_ parts: LookParts, revoke: @escaping @Sendable () async -> Void) {
        used.withLock {
            if !$0.exhausted {
                $0.books[ObjectIdentifier(parts)] = Book(revoke: revoke)
            }
        }
    }

    func release(_ parts: LookParts) {
        used.withLock {
            guard let book = $0.books.removeValue(forKey: ObjectIdentifier(parts)) else { return }
            $0.bytes -= book.bytes
            $0.source -= book.source
        }
    }

    func discardBooks() async {
        let ending = used.withLock { $0.ending }
        await ending?.value
    }

    var exhausted: Bool {
        used.withLock { $0.exhausted }
    }

    var measured: Used {
        used.withLock { $0 }
    }

    func use(_ time: Duration) {
        used.withLock {
            $0.time += time
            _ = $0.check()
        }
    }

    func take(inputs: Int, source: Int = 0, for parts: LookParts? = nil) -> Bool {
        let key = parts.map(ObjectIdentifier.init)
        return used.withLock {
            guard !$0.exhausted, key == nil || $0.books[key] != nil else { return false }
            $0.inputs += inputs
            $0.source += source - ($0.books[key]?.source ?? 0)
            $0.books[key, default: Book()].source = source
            return $0.check()
        }
    }

    /// Replace the estimate as groups close or a book starts over. A limit already reached stays reached.
    func keep(bytes: Int, for parts: LookParts? = nil) -> Bool {
        let key = parts.map(ObjectIdentifier.init)
        return used.withLock {
            guard !$0.exhausted, key == nil || $0.books[key] != nil else { return false }
            $0.bytes += bytes - ($0.books[key]?.bytes ?? 0)
            $0.books[key, default: Book()].bytes = bytes
            return $0.check()
        }
    }

    /// The page's own deadline can expire first, while this read waits for a source.
    @discardableResult
    func stopIfRunning(atDeadline: Bool = false) -> Bool {
        used.withLock {
            if atDeadline || $0.running > 0 {
                $0.stopped = true
            }
            return !$0.check()
        }
    }

    /// End the wait even when a source ignores cancellation. A late answer cannot enter the keeper.
    func read<Value: Sendable>(
        _ work: @escaping @Sendable () async -> Value
    ) async -> Value? {
        let deadline = used.withLock {
            let start = $0.start ?? clock.now()
            $0.start = start
            $0.running += 1
            return start + (Self.timeLimit - $0.time)
        }
        defer {
            used.withLock {
                $0.running -= 1
                if let start = $0.start {
                    let now = clock.now()
                    $0.time += now - start
                    $0.start = $0.running == 0 ? nil : now
                    _ = $0.check()
                }
            }
        }
        guard !exhausted else { return nil }
        let (answers, reply) = AsyncStream<Value>.makeStream()
        let task = Task {
            await reply.yield(work())
            reply.finish()
        }
        let limit = Task {
            await clock.wait(deadline)
            guard !Task.isCancelled else { return }
            _ = self.stopIfRunning()
            reply.finish()
        }
        defer {
            task.cancel()
            limit.cancel()
        }
        return await withTaskCancellationHandler {
            for await answer in answers {
                return answer
            }
            return nil
        } onCancel: {
            task.cancel()
        }
    }
}

extension DaySource {
    /// Reading up to the look costs time. Only inputs for the new interval count towards its work.
    func limited(by budget: LookBudget, after look: Date, parts: LookParts) -> DaySource {
        let cursor = stored?.source(browsers: browsers, positionsOf: parts.id, state: state) ?? self
        return DaySource(browsers: browsers, coverage: coverage, tell: { position, moment in
            guard !budget.exhausted else { throw CancellationError() }
            let told = try await parts.read(cursor, from: position, at: moment)
            let count = told.inputs.inputs.count { input in
                switch input {
                case let .connection(record): record.firstSeen > look
                case let .gap(gap): gap.to > look
                case let .lookedOnly(stretch): stretch.to.map { $0 > look } ?? true
                case let .watermark(mark):
                    if case let .known(through) = mark.observedThrough(.connections) {
                        through > look
                    } else {
                        true
                    }
                }
            }
            guard await budget.take(inputs: count, source: stored?.retainedBytes ?? 0, for: parts) else {
                throw CancellationError()
            }
            return told
        }, state: state)
    }
}
