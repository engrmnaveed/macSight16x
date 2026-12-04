// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Synchronization

/// Readers a test controls: the counters it sets, and System Configuration's answers, which it hands over one at a
/// time. A request for an answer waits until the test gives one, so a test can hold System Configuration up.
final class StandInNetworkReaders: Sendable {
    typealias Kinds = Observed<[ObservedString: NetworkInterfaceKind]>

    private struct Answers {
        var ready: [Kinds] = []
        var waiting: [CheckedContinuation<Kinds, Never>] = []
        var asked = 0
    }

    private let counters: Mutex<[NetworkInterfaceCounters]?>
    private let answers = Mutex(Answers())

    init(_ interfaces: [NetworkInterfaceCounters]?) {
        counters = Mutex(interfaces)
    }

    /// The readers to make a source with. The path is connected and no interface has an address.
    var readers: NetworkReaders {
        NetworkReaders(
            counters: { self.counters.withLock { $0 } },
            kinds: { await self.nextAnswer() },
            addresses: { [:] },
            path: { NetworkPathState(connectivity: .connected, isExpensive: false, isConstrained: false) }
        )
    }

    /// How many times the source asked System Configuration.
    var asked: Int {
        answers.withLock { $0.asked }
    }

    /// Sets the interfaces the next reads see.
    func set(_ interfaces: [NetworkInterfaceCounters]?) {
        counters.withLock { $0 = interfaces }
    }

    /// Gives System Configuration's next answer.
    func answer(_ kinds: Kinds) {
        let waiting = answers.withLock { state -> CheckedContinuation<Kinds, Never>? in
            guard !state.waiting.isEmpty else {
                state.ready.append(kinds)
                return nil
            }
            return state.waiting.removeFirst()
        }
        waiting?.resume(returning: kinds)
    }

    private func nextAnswer() async -> Kinds {
        await withCheckedContinuation { continuation in
            let ready = answers.withLock { state -> Kinds? in
                state.asked += 1
                guard !state.ready.isEmpty else {
                    state.waiting.append(continuation)
                    return nil
                }
                return state.ready.removeFirst()
            }
            if let ready {
                continuation.resume(returning: ready)
            }
        }
    }
}
