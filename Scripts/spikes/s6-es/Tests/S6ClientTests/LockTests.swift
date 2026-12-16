// SPDX-License-Identifier: Apache-2.0

import Dispatch
import EndpointSecurity
@testable import S6Client
@testable import S6Shared
import Testing

/// The one lock, with both clients' handlers and the once-a-minute report running at the same time.
struct LockTests {
    @Test func `both handlers and the report run at once and no count is lost`() throws {
        let rig = Rig()
        rig.tick()
        let fork = Shared(rig.arena.fork(child: MessageArena.Process(key: ProcessKey(pid: 9, version: 1))))
        let open = Shared(rig.arena.fileOpen("/Users/Shared/S6-decoys/a"))
        let each = 4000
        let system = rig.system
        let clock = rig.clock
        let controller = rig.controller
        DispatchQueue.concurrentPerform(iterations: 3) { lane in
            switch lane {
            case 0:
                for _ in 0 ..< each {
                    system.deliver(fork.message, to: .processes)
                }
            case 1:
                for _ in 0 ..< each {
                    system.deliver(open.message, to: .files)
                }
            default:
                for _ in 0 ..< 20 {
                    clock.advance(seconds: 60)
                    controller.tick(now: clock.current)
                }
            }
        }
        let report = try rig.report()
        #expect(report.kinds.first { $0.kind == .fork }?.events == UInt64(each))
        #expect(report.kinds.first { $0.kind == .fileOpen }?.events == UInt64(each))
        #expect(report.fileOpens.first?.opens == UInt64(each))
        #expect(report.run.reportLockHeld.count == 21)
        #expect(report.lineage.forks == UInt64(each))
    }
}

/// A message read by several threads at once.
///
/// `@unchecked Sendable` because a pointer is not: the message is made before the threads start, only read while they
/// run, and freed by the arena after they have all ended.
private struct Shared: @unchecked Sendable {
    let message: UnsafePointer<es_message_t>

    init(_ message: UnsafeMutablePointer<es_message_t>) {
        self.message = UnsafePointer(message)
    }
}
