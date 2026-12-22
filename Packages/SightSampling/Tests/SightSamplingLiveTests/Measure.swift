// SPDX-License-Identifier: Apache-2.0

import Darwin
import Dispatch
import Foundation
import SightCore
import SightSampling
@testable import SightSamplingLive
import Synchronization

/// What the provider's measurements share: which one was asked for, their settings, and a provider over the test's
/// own processes. A measurement reads no program but the test process, its parent chain and processes it starts
/// itself, and prints counts and times only.
enum Measure {
    /// The measurement asked for (`SIGHT_MEASURE`).
    static var asked: String? {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE"]
    }

    /// A whole-number setting from the environment, or `value`.
    static func setting(_ name: String, default value: Int) -> Int {
        ProcessInfo.processInfo.environment[name].flatMap(Int.init) ?? value
    }

    /// A duration in whole milliseconds, for printing.
    static func milliseconds(_ duration: Duration) -> Int64 {
        let parts = duration.components
        return parts.seconds * 1000 + parts.attoseconds / 1_000_000_000_000_000
    }

    /// Whether the real-interval runs read the test's processes as another account's (`SIGHT_MEASURE_ACCOUNT=other`):
    /// along that path, with no folder and no sockets read, since the provider then takes another account for the
    /// person's.
    static var asAnotherAccount: Bool {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_ACCOUNT"] == "other"
    }

    /// Whether the real-interval runs read on a queue of a higher quality of service than the provider's own
    /// (`SIGHT_MEASURE_QUEUE=user-initiated`), to see what the quality of service does to the CPU time a look takes.
    static var onUserInitiatedQueue: Bool {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_QUEUE"] == "user-initiated"
    }

    /// The queue the fork watch's rounds read on: the live provider's (`SerialReadQueue` of the default quality of
    /// service); with `SIGHT_MEASURE_ROUNDS=utility` one like the looks', with `user-initiated` one of that quality of
    /// service; with `inline`, none: the reads run on the caller, the provider's actor, to see what the hop to a queue
    /// costs a round.
    static var roundQueue: any SamplingReadQueue {
        switch ProcessInfo.processInfo.environment["SIGHT_MEASURE_ROUNDS"] {
        case "utility": SerialReadQueue()
        case "user-initiated": SerialReadQueue(qualityOfService: .userInitiated, label: "rounds")
        case "inline": OnTheCaller()
        default: SerialReadQueue(qualityOfService: .default, label: "rounds")
        }
    }

    /// Runs reads at once, on the caller: for measuring only.
    struct OnTheCaller: SamplingReadQueue {
        func perform<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
            work()
        }
    }

    /// A read queue like `SerialReadQueue`, of the user-initiated quality of service.
    struct UserInitiatedQueue: SamplingReadQueue {
        let queue = DispatchQueue(label: SightProduct.bundleIdentifierPrefix + ".measure.reads", qos: .userInitiated)

        func perform<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
            await withCheckedContinuation { continuation in
                queue.async {
                    continuation.resume(returning: work())
                }
            }
        }
    }

    /// A provider on the live socket and signing readers, the live clock, unless given another, and read queue, listing
    /// the test's own processes only.
    static func provider(
        over tree: OwnTree,
        signing: SigningQueue = SigningQueue(reader: LiveSigningReader()),
        asAnotherAccount: Bool = false,
        queue: (any SamplingReadQueue)? = nil,
        clock: any SamplingClock = LiveSamplingClock(),
        forkWatch: (any ForkWatch)? = nil
    ) -> SamplingProvider {
        SamplingProvider(
            configuration: SamplingConfiguration(
                personUserID: asAnotherAccount ? UInt32.max - 1 : LiveProcessReader.currentUserID,
                connectionIDBase: UUID()
            ),
            processes: OwnTreeReader(tree, asAnotherAccount: asAnotherAccount),
            sockets: LiveSocketReader(),
            signing: signing,
            queue: queue ?? (onUserInitiatedQueue ? UserInitiatedQueue() : SerialReadQueue()),
            clock: clock,
            forkWatch: forkWatch ?? NoForkWatch()
        )
    }

    /// CPU seconds `work` takes, run `times` times back to back, per run.
    static func cpu(times: Int, _ work: () -> Void) -> Double {
        let before = Usage.now().cpu
        for _ in 0 ..< times {
            work()
        }
        return (Usage.now().cpu - before) / Double(times)
    }
}

/// When one look's reads began and ended, on the continuous clock.
struct ReadWindow {
    var start: ContinuousClock.Instant
    var end: ContinuousClock.Instant
}

/// A read queue like the provider's own that notes, on the continuous clock, when each look's reads began and
/// ended: the span in which a look read the sockets.
final class TimedReads: SamplingReadQueue {
    private let queue = SerialReadQueue()
    private let windows = Mutex<[ReadWindow]>([])

    func perform<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await queue.perform { [self] in
            let start = ContinuousClock.now
            let value = work()
            let end = ContinuousClock.now
            windows.withLock { $0.append(ReadWindow(start: start, end: end)) }
            return value
        }
    }

    /// Every look's reads, in order.
    var recorded: [ReadWindow] {
        windows.withLock { $0 }
    }
}
