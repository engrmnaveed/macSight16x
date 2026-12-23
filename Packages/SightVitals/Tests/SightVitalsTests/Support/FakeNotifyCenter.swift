// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Synchronization

/// A notify(3) center for tests: it counts registrations, and fires their handlers when the test says.
final class FakeNotifyCenter: Sendable {
    private struct Registration {
        let name: String
        let handler: @Sendable () -> Void
    }

    private struct State {
        var nextToken: Int32 = 1
        var active: [Int32: Registration] = [:]
        var registered = 0
    }

    private let state = Mutex(State())
    /// Says so each time a registration is cancelled.
    private let (cancellations, cancelled) = AsyncStream<Void>.makeStream()
    /// The status every registration is refused with, or `nil` when registrations succeed.
    private let refusal: UInt32?

    init(refusing status: UInt32? = nil) {
        refusal = status
    }

    /// The seam the sources take.
    var center: NotifyCenter {
        NotifyCenter(
            register: { name, handler in
                if let status = self.refusal {
                    return .failed(status: status)
                }
                return self.state.withLock { state in
                    let token = state.nextToken
                    state.nextToken += 1
                    state.active[token] = Registration(name: name, handler: handler)
                    state.registered += 1
                    return .registered(token: token)
                }
            },
            cancel: { token in
                _ = self.state.withLock { $0.active.removeValue(forKey: token) }
                self.cancelled.yield()
            }
        )
    }

    /// The names registered and not cancelled, sorted.
    var activeNames: [String] {
        state.withLock { $0.active.values.map(\.name) }.sorted()
    }

    /// How many registrations were ever made.
    var registered: Int {
        state.withLock { $0.registered }
    }

    /// Returns once every registration made has been cancelled, or once the test is cancelled.
    func waitUntilNoneIsActive() async {
        guard !activeNames.isEmpty else { return }
        for await _ in cancellations where activeNames.isEmpty {
            return
        }
    }

    /// Calls every active handler for `name` once, as the system would on a notification.
    func fire(_ name: String) {
        let handlers = state.withLock { $0.active.values.filter { $0.name == name }.map(\.handler) }
        for handler in handlers {
            handler()
        }
    }
}
