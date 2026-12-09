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

    /// The system's: one DiskArbitration session for each watch (`DiskArbitration/DASession.h`,
    /// `DiskArbitration/DiskArbitration.h`). Every session is opened, closed and called back on one utility queue,
    /// which every watch shares, so a call to DiskArbitration never runs on the caller's thread.
    static let system: VolumeEvents = {
        let queue = DispatchQueue(label: SightProduct.bundleIdentifierPrefix + ".vitals.volume-events", qos: .utility)
        return VolumeEvents(watch: { handler in
            let session = VolumeEventsSession(handler: handler, queue: queue)
            session.start()
            return { session.stop() }
        })
    }()

    /// Watches nothing: for sources made in tests, so that a disk mounted on the Mac running them cannot change
    /// what they see.
    static let silent = VolumeEvents(watch: { _ in {} })
}
