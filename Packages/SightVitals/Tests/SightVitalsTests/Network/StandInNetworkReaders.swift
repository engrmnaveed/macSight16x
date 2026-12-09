// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Synchronization

/// Readers a test controls: the counters and addresses it sets, System Configuration's answers, which it hands over
/// one at a time, and the path monitor's answers, which it gives to the path watcher's handler as the monitor would.
/// A request for an answer waits until the test gives one, so a test can hold System Configuration up. No path
/// monitor runs.
final class StandInNetworkReaders: Sendable {
    typealias Kinds = Observed<[ObservedString: NetworkInterfaceKind]>
    typealias Addresses = [ObservedString: NetworkAddressReader.Addresses]

    static let connected = NetworkPathState(connectivity: .connected, isExpensive: false, isConstrained: false)

    private struct Answers {
        var ready: [Kinds] = []
        var waiting: [CheckedContinuation<Kinds, Never>] = []
        var asked = 0
    }

    private let counters: Mutex<[NetworkInterfaceCounters]?>
    private let addressList = Mutex<Addresses>([:])
    private let answers = Mutex(Answers())
    /// The path as the stand-in monitor last gave it, and the requests a change of path asks through.
    private let latestPath = NetworkPathWatcher.Latest(StandInNetworkReaders.connected)
    private let pathRequests = WatcherRequests()

    init(_ interfaces: [NetworkInterfaceCounters]?) {
        counters = Mutex(interfaces)
    }

    /// The readers to make a source with. The path is connected and no interface has an address until the test
    /// says otherwise.
    var readers: NetworkReaders {
        NetworkReaders(
            counters: { self.counters.withLock { $0 } },
            kinds: { await self.nextAnswer() },
            addresses: { self.addressList.withLock { $0 } },
            path: { self.latestPath.current },
            connectEvents: { self.pathRequests.connect($0) }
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

    /// Sets the addresses the next facts reads see.
    func set(addresses: Addresses) {
        addressList.withLock { $0 = addresses }
    }

    /// Gives the path watcher's handler an answer, as the path monitor would when the path changes.
    func pathChanged(to state: NetworkPathState? = StandInNetworkReaders.connected) {
        NetworkPathWatcher.handle(state, latest: latestPath, requests: pathRequests)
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
