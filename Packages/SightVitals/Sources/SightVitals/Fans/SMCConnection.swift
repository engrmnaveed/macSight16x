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
// The same method can write to the controller. What a call does is in its block. So each block is compared with the
// questions the project asks, here, before the call: one that is not among them does not leave, however it was made.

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
        return sender(on: connection)
    }

    /// Sends on this connection, and closes it when the last copy of the sender has gone.
    static func sender(on connection: io_connect_t) -> Sender {
        let handle = Handle(connection)
        return { block throws(SMCFailure) in try handle.send(block) }
    }

    /// Every block that may be sent: for each key, how its value is laid out, and the value.
    private static let questions = Set(
        ([FanKey.count] + FanKey.fans.flatMap { [$0.speed, $0.minimum, $0.maximum] })
            .flatMap { [SMCBlock.layout(of: $0).bytes, SMCBlock.value(of: $0).bytes] }
    )

    /// Whether a block is, byte for byte, one of the project's questions. The two commands that read are written out
    /// here too, so that this does not rest on the code that makes the blocks.
    private static func isQuestion(_ bytes: [UInt8]) -> Bool {
        bytes.count == SMCBlock.size && [5, 9].contains(bytes[42]) && questions.contains(bytes)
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
            let bytes = block.bytes
            guard isQuestion(bytes) else { throw .notAQuestion }
            var answer = [UInt8](repeating: 0, count: SMCBlock.size)
            var size = answer.count
            let status = IOConnectCallStructMethod(connection, 2, bytes, bytes.count, &answer, &size)
            guard status == KERN_SUCCESS else { throw .refused(status) }
            return Array(answer.prefix(size))
        }
    }
}
