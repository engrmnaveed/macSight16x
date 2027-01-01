// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Reads how fast the Mac's fans turn, from the System Management Controller, and sets nothing there
/// (docs/engineering/vitals/fans.md).
///
/// The controller's keys are not documented, so a macOS release can take them away: the source is then unavailable. The
/// connection to it is kept between reads, opened anew after a refusal, and closed when a run ends. Every call runs off
/// the shared pool (`OffPoolReader`).
public actor FanSource: MetricSource {
    /// How many times a request looks before it concludes that this Mac has no fans, or does not say how they turn.
    static let attempts = 3

    private static let log = SightLog(.vitals)

    /// What a look at the controller found.
    private enum Look: Sendable {
        /// This many fans, one of which at least gave its speed.
        case fans(Int)
        /// That the Mac has none.
        case noFans
        /// Nothing that can be used, and why when a call was refused.
        case nothing(SMCFailure?)
        /// It did not look: the request was cancelled, or a call ahead of it is stuck.
        case didNotLook
    }

    /// The source's identifier.
    public nonisolated let id = FanMetric.source

    private let open: SMCConnection.Opener
    private let pause: Duration
    private let reads: OffPoolReader
    private var latest = LatestCapabilities()
    /// The connection, while there is one that no call was refused on.
    private var reader: FanReader?
    /// How many times the source has let go, so that a call begun before that does not bring its connection back.
    private var letGos = 0
    /// How many fans the Mac has, once a request in this run has found some. From then on a request that finds none is,
    /// like one failed read, no proof that they are gone (docs/decisions.md #30 d): fans do not leave. The last answer
    /// stands, and the reads show gaps until the fans are back or the run ends.
    private var count: Int?

    /// Makes a source that reads this Mac's fans.
    public init() {
        self.init(open: { name throws(SMCFailure) in try SMCConnection.open(name) }, pause: .milliseconds(250))
    }

    /// Makes a source that opens the controller through `open`, on `reads`, waiting `pause` between a request's looks.
    init(
        open: @escaping SMCConnection.Opener,
        pause: Duration = .zero,
        reads: OffPoolReader = OffPoolReader(label: SightProduct.bundleIdentifierPrefix + ".vitals.fans")
    ) {
        self.open = open
        self.pause = pause
        self.reads = reads
    }

    /// Begins a run, in which no request has found a fan yet.
    public func connect(_: SourceRequests) async {
        count = nil
    }

    /// Reports the fans' speed, read on the standard rule, when the Mac has fans and one at least gives it.
    ///
    /// When three looks do not find that, the source is unavailable, unless a request in this run has found fans. The
    /// Mac has none if every look said so; otherwise it does not tell. A request that could not look learns nothing and
    /// repeats the last answer. Before there is one, it reports a source that covers nothing yet, whose reads fail
    /// until the sampler asks again.
    public func capabilities() async -> SourceCapabilities {
        let ask = latest.ask()
        var saysNone = true
        var failure: SMCFailure?
        for attempt in 1 ... Self.attempts {
            switch await look() {
            case let .fans(found):
                let answer = SourceCapabilities(coverage: [FanMetric.speed: .exact])
                if latest.answer(ask, with: answer) {
                    count = found
                }
                return answer
            case .didNotLook:
                return repeatLast(as: ask)
            case .noFans:
                break
            case let .nothing(reason):
                saysNone = false
                failure = reason
            }
            if attempt < Self.attempts {
                // A cancelled request does not wait. Its next look does not begin.
                try? await Task.sleep(for: pause)
            }
        }
        guard count == nil else { return repeatLast(as: ask) }
        if !saysNone {
            logMissing(failure)
        }
        let answer = SourceCapabilities.unavailable(saysNone ? .hardwareAbsent : .interfaceMissing)
        latest.answer(ask, with: answer)
        return answer
    }

    /// Reads every fan's speed once. A read in which a call is refused, or no fan gives a speed, is one failed read. A
    /// fan that gives none beside one that does is unknown.
    public func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        let speeds = try await read { reader, count throws(SMCFailure) in try reader.speeds(of: count) }
        guard speeds.contains(where: { $0 != nil }) else { throw .readFailed }
        return FanFigures.readings(from: speeds)
    }

    /// The fans and their limits, read now.
    public func readFacts() async throws(SampleFailure) -> (any VitalsFacts)? {
        try await FanFacts(fans: read { reader, count throws(SMCFailure) in try reader.limits(of: count) })
    }

    /// Closes the connection to the controller, when a run ends. One that a call still uses is closed after that call.
    public func letGo() async {
        letGos += 1
        reader = nil
    }

    // MARK: - The connection

    /// Asks for something of each fan, over the connection there is or a new one. Fails when a call is refused, and the
    /// connection is then closed.
    private func read<Value: Sendable>(
        _ question: @escaping @Sendable (inout FanReader, Int) throws(SMCFailure) -> Value
    ) async throws(SampleFailure) -> Value {
        guard let count else { throw .readFailed }
        let result = try await ask { reader throws(SMCFailure) in try question(&reader, count) }
        guard case let .success(value) = result else { throw .readFailed }
        return value
    }

    /// Asks how many fans there are, and each for its speed once.
    private func look() async -> Look {
        do {
            let result = try await ask { reader throws(SMCFailure) -> Look in
                guard let count = try reader.count() else { return .nothing(nil) }
                guard count > 0 else { return .noFans }
                return try reader.speeds(of: count).contains { $0 != nil } ? .fans(count) : .nothing(nil)
            }
            switch result {
            case let .success(found): return found
            case let .failure(reason): return .nothing(reason)
            }
        } catch {
            return .didNotLook
        }
    }

    /// Asks the controller off the shared pool, and keeps the connection for the next time if there still is one.
    private func ask<Value: Sendable>(
        _ question: @escaping @Sendable (inout FanReader) throws(SMCFailure) -> Value
    ) async throws(SampleFailure) -> Result<Value, SMCFailure> {
        let open = open
        let kept = reader
        let before = letGos
        let (answer, after) = try await reads.run { FanReader.ask(kept, orOpen: open, for: question) }
        // A connection from before the source let go is not kept after it.
        if before == letGos {
            reader = after
        }
        return answer
    }

    // MARK: - Answers

    private func repeatLast(as ask: Int) -> SourceCapabilities {
        let last = latest.reported ?? SourceCapabilities(coverage: [:])
        latest.answer(ask, with: last)
        return last
    }

    /// Says why the fans cannot be read, once: not again for each request that finds the same.
    private func logMissing(_ failure: SMCFailure?) {
        guard latest.reported != .unavailable(.interfaceMissing) else { return }
        switch failure {
        case let .refused(status):
            Self.log.notice("No fan speeds: the controller refused with status \(status, privacy: .public)")
        case .noDriver:
            Self.log.notice("No fan speeds: the controller was not found")
        case .notAQuestion:
            Self.log.error("No fan speeds: this app made a block that is not a question, and did not send it")
        case nil:
            Self.log.notice("No fan speeds: the controller gave none that can be used")
        }
    }

    public func discardAnswer() async {
        latest.forget()
        count = nil
        reader = nil
    }
}
