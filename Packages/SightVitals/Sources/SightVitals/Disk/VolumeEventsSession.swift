// SPDX-License-Identifier: Apache-2.0

import DiskArbitration
import Dispatch
import SightCore
import Synchronization

/// One DiskArbitration session that calls a handler on every event of every disk: a disk appeared or disappeared, or
/// a volume was mounted, unmounted or renamed (`DiskArbitration/DiskArbitration.h`).
///
/// Every call to DiskArbitration is made on `queue`, which the session's callbacks also come on, one at a time:
/// creating the session and registering its callbacks talk to the system's disk arbitration daemon, so they never run
/// on the caller's thread. A callback reads nothing about the disk it is given, neither its description nor its name;
/// it only calls the handler.
///
/// **The callbacks' context outlives the session.** DiskArbitration takes the context as a bare pointer, and its
/// headers promise nothing about a callback after the session is unregistered or unscheduled. So the context is
/// retained once when the session is made and never released: it is kept for the life of the process, whatever
/// DiskArbitration does. Stopping empties it at once, so a callback that comes late finds no handler and does
/// nothing. What stays is one small object for each session ever made, a lock and an empty slot: a few dozen bytes.
/// The app makes one session, with its `disk.space` source.
final class VolumeEventsSession: Sendable {
    /// What a callback reaches: the handler until the session is stopped, and nothing after.
    final class Context: Sendable {
        private let handler: Mutex<(@Sendable () -> Void)?>

        init(_ handler: @escaping @Sendable () -> Void) {
            self.handler = Mutex(handler)
        }

        /// Lets go of the handler: every call that looks for it from now on does nothing.
        func empty() {
            handler.withLock { $0 = nil }
        }

        /// Calls the handler, if it is still there. The lock is not held during the call, so a call that took the
        /// handler just before `empty()` may still be running, or may still start it, after `empty()` has returned.
        func call() {
            handler.withLock { $0 }?()
        }

        /// What every callback does with the context pointer DiskArbitration gives it back.
        static func call(from pointer: UnsafeMutableRawPointer?) {
            guard let pointer else { return }
            Unmanaged<Context>.fromOpaque(pointer).takeUnretainedValue().call()
        }
    }

    private static let log = SightLog(.vitals)

    private static let appeared: DADiskAppearedCallback = { _, context in
        Context.call(from: context)
    }

    private static let disappeared: DADiskDisappearedCallback = { _, context in
        Context.call(from: context)
    }

    private static let descriptionChanged: DADiskDescriptionChangedCallback = { _, _, context in
        Context.call(from: context)
    }

    /// Opens a session with the system's disk arbitration daemon, or gives `nil` when it refuses one.
    typealias Opener = @Sendable () -> DASession?

    /// The system's way to open a session (`DiskArbitration/DASession.h`).
    static let openWithSystem: Opener = {
        DASessionCreate(kCFAllocatorDefault)
    }

    /// What a session does when the system refuses it: one line in the log, in fixed words. The source still reads
    /// on its own slots.
    static let logRefusal: @Sendable () -> Void = {
        log.error("DiskArbitration refused a session: volumes are read on their own slots only")
    }

    /// What every callback reaches. Internal so a test can call it as a callback would.
    let context: Context
    private let queue: DispatchQueue
    private let openSession: Opener
    private let refused: @Sendable () -> Void
    /// The open session, or `nil` before it is opened, after it is closed, or when the system refused it. Touched
    /// only on `queue`.
    private let session = Mutex<DASession?>(nil)

    /// Makes a session that calls `handler`, opened on `queue` by `openSession` and closed there, which calls
    /// `refused` once if the opening gives none. The system's opener and the log by default; a test passes others,
    /// so that no session with the system is ever opened in it.
    init(
        handler: @escaping @Sendable () -> Void,
        queue: DispatchQueue,
        opening openSession: @escaping Opener = openWithSystem,
        onRefusal refused: @escaping @Sendable () -> Void = logRefusal
    ) {
        context = Context(handler)
        self.queue = queue
        self.openSession = openSession
        self.refused = refused
        // Retained once and never released, so that no callback can reach a context that is gone (above).
        _ = Unmanaged.passRetained(context)
    }

    /// Opens the session on its queue, and returns at once.
    func start() {
        queue.async { self.open() }
    }

    /// Empties the context at once, then closes the session on its queue. From the moment the context is empty, a
    /// callback that looks for the handler finds none. A callback that took the handler just before may still call
    /// it once, after this has returned: the handler only leaves a note for a run, so nothing depends on more.
    func stop() {
        context.empty()
        queue.async { self.close() }
    }

    private var contextPointer: UnsafeMutableRawPointer {
        Unmanaged.passUnretained(context).toOpaque()
    }

    /// Opens the session and registers its callbacks. Runs on `queue`; the lock is never waited for, since only
    /// `queue` takes it.
    private func open() {
        let context = context
        let queue = queue
        let openSession = openSession
        let isOpen = session.withLock { session in
            guard let opened = openSession() else { return false }
            let pointer = Unmanaged.passUnretained(context).toOpaque()
            // Every disk, so that a share or an image that arrives mounted, and a volume yanked, are seen as well as a
            // mount, an unmount or a rename.
            DARegisterDiskAppearedCallback(opened, nil, Self.appeared, pointer)
            DARegisterDiskDisappearedCallback(opened, nil, Self.disappeared, pointer)
            DARegisterDiskDescriptionChangedCallback(opened, nil, Self.watchedKeys(), Self.descriptionChanged, pointer)
            DASessionSetDispatchQueue(opened, queue)
            session = opened
            return true
        }
        if !isOpen {
            // Once for the source's life: a session is opened once, and nothing is registered, so no callback comes.
            refused()
        }
    }

    private func close() {
        session.withLock { session in
            guard let opened = session else { return }
            DAUnregisterCallback(opened, unsafeBitCast(Self.appeared, to: UnsafeMutableRawPointer.self), contextPointer)
            DAUnregisterCallback(
                opened,
                unsafeBitCast(Self.disappeared, to: UnsafeMutableRawPointer.self),
                contextPointer
            )
            DAUnregisterCallback(
                opened,
                unsafeBitCast(Self.descriptionChanged, to: UnsafeMutableRawPointer.self),
                contextPointer
            )
            DASessionSetDispatchQueue(opened, nil)
            session = nil
        }
    }

    /// The description keys whose change is watched, by this code's choice: the volume's path, which changes when it
    /// is mounted or unmounted, and its name, which changes when it is renamed, two constants of
    /// `DiskArbitration/DADisk.h`. The header's ready-made sets `kDADiskDescriptionWatchVolumePath` and
    /// `kDADiskDescriptionWatchVolumeName` are not used: they are mutable globals, which Swift 6 does not let code
    /// read safely, and the header does not say what they hold. What was seen of them on one release is in
    /// docs/engineering/vitals/disk.md §9.
    private static func watchedKeys() -> CFArray {
        [kDADiskDescriptionVolumePathKey, kDADiskDescriptionVolumeNameKey] as CFArray
    }
}
