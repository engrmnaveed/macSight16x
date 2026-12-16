// SPDX-License-Identifier: Apache-2.0

import EndpointSecurity
#if SWIFT_PACKAGE
    @testable import S6Shared
#endif

/// What one client does with each message. The system calls it for one message at a time per client, on a thread of
/// its own; the two clients' handlers can run at once, and meet only at the state's lock.
///
/// Per message it reads the continuous clock, reads the message (`MessageReader`), takes the lock once to count, reads
/// the clock again under the lock, and returns. It does no I/O, never logs, keeps nothing of the message, asks the
/// system nothing, never answers the message and waits for nothing but the lock.
struct MessageHandler: Sendable {
    let role: ClientRole
    let state: SharedState
    let own: OwnIdentity?
    let clock: any SpikeClock
    /// The continuous clock when the client started, from which minutes are counted.
    let started: UInt64
    /// The watch paths, the same the controller makes the file client's mute targets from.
    let watchPaths: [WatchPath]

    func handle(_ message: UnsafePointer<es_message_t>) {
        let began = clock.continuousNanoseconds()
        let minute = MinuteClock.minute(start: started, now: began)
        var reader = MessageReader(message, own: own)
        let reading = reader.header(minute: minute, role: role)
        guard case let .counted(header) = reading else {
            state.withLock { $0.run.countApart(reading) }
            return
        }
        let body = reader.body(of: header.kind)
        let role = role
        let clock = clock
        let watchPaths = watchPaths
        state.withLock { state in
            state.spike.noteMessage(header.facts)
            state.spike.noteFirstMessage(role, at: ClockRecord(wallMs: header.wallMs, continuousNs: began))
            Self.count(body, minute: minute, reader: &reader, watchPaths: watchPaths, into: &state)
            state.run.spansWithoutBytes &+= reader.unreadable
            let ended = clock.continuousNanoseconds()
            state.spike.noteHandling(header.kind, nanoseconds: ended >= began ? ended - began : 0, minute: minute)
        }
    }

    /// Counts what one message says. Called under the lock; reads the watched path and the lab tool's working folder
    /// there, because both are compared with the home folder, which the lock holds.
    private static func count(
        _ body: MessageBody,
        minute: UInt64,
        reader: inout MessageReader,
        watchPaths: [WatchPath],
        into state: inout HandlerState
    ) {
        switch body {
        case let .processStart(before, after, fromOurLab):
            state.spike.lineage.programStart(before: before, after: after)
            // P2-1: the first working folder of our lab tool that is a home folder, and nothing after it.
            if fromOurLab, state.home == nil {
                if let home = reader.workingFolder() {
                    state.home = home
                } else {
                    state.run.homeCandidatesRefused &+= 1
                }
            }
        case let .fork(parent, child):
            state.spike.lineage.fork(parent: parent, child: child)
        case let .processEnd(process):
            state.spike.lineage.end(process)
        case var .permissionChange(record):
            record.minute = minute
            state.spike.notePermissionChange(record)
        case var .startupItem(record):
            record.minute = minute
            state.spike.noteStartupItem(record)
        case let .fileOpen(access, opener):
            let target = reader.openedTarget(home: state.home, paths: watchPaths)
            state.spike.noteFileOpen(target: target, access: access, opener: opener)
        }
    }
}
