// SPDX-License-Identifier: Apache-2.0

import Darwin
import IOKit

// UNDOCUMENTED INTERFACE (docs/decisions.md #42 C).
//
// Opening a driver and calling a method of it are documented (`IOKit/IOKitLib.h`). What the driver of the System
// Management Controller expects is not: its method 2 takes a block of 80 bytes and gives one back
// (docs/engineering/spikes/S2-sensors.md §10). A macOS release can change or refuse any of it, which leaves the app
// without fan speeds and nothing worse.
//
// The same method can write to the controller. What a call does is in its block, and `SMCBlock` can make none that
// writes.

/// Opens a driver and sends it blocks. It makes the calls and nothing else: the caller names the driver's class, and
/// what is asked is in the blocks, so a test that stands in for it sees everything.
enum SMCConnection {
    /// Opens the first driver of a class, or says why not.
    typealias Opener = @Sendable (_ className: String) throws(SMCFailure) -> Sender

    /// Sends a block and gives the answer's bytes. The connection is closed when the last copy of this has gone.
    typealias Sender = @Sendable (SMCBlock) throws(SMCFailure) -> [UInt8]

    /// Opens the first driver of this class on this Mac.
    static func open(_ className: String) throws(SMCFailure) -> Sender {
        // IOServiceGetMatchingService takes over the matching dictionary, so it is not released here.
        guard let matching = IOServiceMatching(className) else { throw .noDriver }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { throw .noDriver }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        let status = IOServiceOpen(service, mach_task_self_, 0, &connection)
        guard status == KERN_SUCCESS else { throw .refused(status) }
        let handle = Handle(connection)
        return { block throws(SMCFailure) in try handle.send(block) }
    }

    /// Holds the connection for as long as something can be sent on it, and closes it after.
    private final class Handle: Sendable {
        private let connection: io_connect_t

        init(_ connection: io_connect_t) {
            self.connection = connection
        }

        deinit {
            IOServiceClose(connection)
        }

        func send(_ block: SMCBlock) throws(SMCFailure) -> [UInt8] {
            var answer = [UInt8](repeating: 0, count: SMCBlock.size)
            var size = answer.count
            let status = IOConnectCallStructMethod(connection, 2, block.bytes, block.bytes.count, &answer, &size)
            guard status == KERN_SUCCESS else { throw .refused(status) }
            return Array(answer.prefix(size))
        }
    }
}
