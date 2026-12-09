// SPDX-License-Identifier: Apache-2.0

import IOKit.ps
import SightCore
import Synchronization

/// Watches the two documented power source notifications for one source, and passes each on to the sampler.
///
/// `kIOPSNotifyPowerSource` comes when the active power source changes, as when an adapter is connected or
/// disconnected: the source asks for a read at the next whole second. `kIOPSNotifyAttach` comes when a power source
/// is attached or detached, such as a battery found late at boot or a UPS: the source asks for its capabilities
/// again, and for a read. Both are from `IOKit/ps/IOPowerSources.h`; no other name is watched
/// (docs/engineering/vitals/battery.md).
///
/// The watcher registers the first time its source is connected, and its registrations end when it goes, with its
/// source. A handler only calls the run's requests (`WatcherRequests`).
final class PowerSourcesWatcher: Sendable {
    /// The active power source changed.
    static let sourceChanged: String = kIOPSNotifyPowerSource
    /// A power source was attached or detached.
    static let attached: String = kIOPSNotifyAttach

    private static let log = SightLog(.vitals)

    private let center: NotifyCenter
    /// Whether a refused registration should be logged: not for `NotifyCenter.silent`, which refuses by design.
    private let logsRefusals: Bool
    private let requests = WatcherRequests()
    /// The tokens of the registrations, or `nil` before the first connection.
    private let tokens = Mutex<[Int32]?>(nil)

    init(center: NotifyCenter, logsRefusals: Bool = true) {
        self.center = center
        self.logsRefusals = logsRefusals
    }

    deinit {
        for token in tokens.withLock({ $0 }) ?? [] {
            center.cancel(token)
        }
    }

    /// Hands the watcher a run's requests, and registers the first time.
    func connect(_ requests: SourceRequests) {
        self.requests.connect(requests)
        let isFirst = tokens.withLock { tokens in
            guard tokens == nil else { return false }
            tokens = []
            return true
        }
        guard isFirst else { return }
        // Weak: a registration must not keep its watcher alive, or the watcher would never cancel it.
        let registrations = [
            center.register(Self.sourceChanged) { [weak self] in
                self?.requests.readSoon()
            },
            center.register(Self.attached) { [weak self] in
                self?.requests.capabilitiesChanged()
                self?.requests.readSoon()
            },
        ]
        var registered: [Int32] = []
        var refusal: UInt32?
        for registration in registrations {
            switch registration {
            case let .registered(token): registered.append(token)
            case let .failed(status): refusal = refusal ?? status
            }
        }
        tokens.withLock { $0 = registered }
        if let refusal, logsRefusals {
            // Once, for the source's life: it still reads on its own slots, only no sooner on an event.
            Self.log.error("Power source notifications refused: notify status \(refusal, privacy: .public)")
        }
    }
}
