// SPDX-License-Identifier: Apache-2.0

import Synchronization

/// Watches every disk for one `disk.space` source, and passes each event on to the sampler.
///
/// A disk that appears or disappears, or a volume that is mounted, unmounted or renamed, asks for a read at the next
/// whole second and for the source's facts, so the volume list and its space are published within a second rather
/// than at the source's next slot, up to a minute away when nobody watches disk space
/// (docs/engineering/vitals/disk.md §9).
///
/// The watcher starts watching the first time its source is connected, and stops when it goes, with its source. A
/// handler only calls the run's requests (`WatcherRequests`).
final class VolumeWatcher: Sendable {
    private struct Watch {
        var isStarted = false
        /// What ends the watch, once it has started.
        var stop: (@Sendable () -> Void)?
    }

    /// What the watcher watches once it starts.
    let events: VolumeEvents
    private let requests = WatcherRequests()
    private let watch = Mutex(Watch())

    init(events: VolumeEvents) {
        self.events = events
    }

    deinit {
        watch.withLock { $0.stop }?()
    }

    /// Hands the watcher a run's requests, and starts watching the first time.
    func connect(_ requests: SourceRequests) {
        self.requests.connect(requests)
        let isFirst = watch.withLock { watch in
            defer { watch.isStarted = true }
            return !watch.isStarted
        }
        guard isFirst else { return }
        // The handler holds the requests, not the watcher, which stops the watch when it goes.
        let stop = events.watch { [requests = self.requests] in
            Self.handle(requests)
        }
        watch.withLock { $0.stop = stop }
    }

    /// What the handler does with each event: it asks for a read at the next whole second and for the facts, in one
    /// note, and nothing more. The disk the event is about is not looked at.
    static func handle(_ requests: WatcherRequests) {
        requests.readSoonWithFacts()
    }
}
