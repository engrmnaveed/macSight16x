// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore

/// Calls a handler whenever a disk appears or disappears, or a volume is mounted, unmounted or renamed, behind a
/// seam: DiskArbitration's in the app, one the tests fire by hand.
struct VolumeEvents: Sendable {
    /// Starts calling `handler` on every event of every disk, and returns the call that stops it. Neither call waits
    /// on the system. The handler may be called on any thread. Once the stop has returned no new event reaches it,
    /// but a call that was already on its way may still come.
    let watch: @Sendable (_ handler: @escaping @Sendable () -> Void) -> @Sendable () -> Void

    /// The queue every DiskArbitration session of these events is opened, closed and called back on, or `nil` for
    /// events that are not DiskArbitration's. A test tells by it what a source watches, without starting a watch.
    let sessionQueue: DispatchQueue?

    /// Events that `watch` starts and stops, on `sessionQueue` when they are DiskArbitration's.
    init(
        sessionQueue: DispatchQueue? = nil,
        watch: @escaping @Sendable (_ handler: @escaping @Sendable () -> Void) -> @Sendable () -> Void
    ) {
        self.sessionQueue = sessionQueue
        self.watch = watch
    }

    /// The system's: one DiskArbitration session for each watch (`DiskArbitration/DASession.h`,
    /// `DiskArbitration/DiskArbitration.h`). Every session is opened, closed and called back on one utility queue,
    /// which every watch shares, so a call to DiskArbitration never runs on the caller's thread.
    static let system = sessions(
        on: DispatchQueue(label: SightProduct.bundleIdentifierPrefix + ".vitals.volume-events", qos: .utility)
    )

    /// One `VolumeEventsSession` for each watch, on `queue`, opened by `openSession`, which calls `refused` if the
    /// opening gives none: the system's with the defaults, and for tests a refusal, so that no session with the
    /// system is opened.
    static func sessions(
        on queue: DispatchQueue,
        opening openSession: @escaping VolumeEventsSession.Opener = VolumeEventsSession.openWithSystem,
        onRefusal refused: @escaping @Sendable () -> Void = VolumeEventsSession.logRefusal
    ) -> VolumeEvents {
        VolumeEvents(sessionQueue: queue, watch: { handler in
            let session = VolumeEventsSession(handler: handler, queue: queue, opening: openSession, onRefusal: refused)
            session.start()
            return { session.stop() }
        })
    }

    /// Watches nothing: for sources made in tests, so that a disk mounted on the Mac running them cannot change
    /// what they see.
    static let silent = VolumeEvents(watch: { _ in {} })
}
