// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightFlows
import Synchronization

/// The recorder sees many failures on a full disk. Keep the first code until a batch goes through.
/// Refusals are independent of that count and always identify the rule or constraint.
final class FlowWriteLog: Sendable {
    enum Line: Sendable, Equatable {
        case refused(FlowRefusal)
        case invalid(FlowValueRefusal)
        case constraint(Int32)
        case noRoom
        case failed(Int32)
        case recovered(Int)
    }

    private let failures = Mutex(0)
    private let send: @Sendable (StaticString, Line) -> Void

    init(send: @escaping @Sendable (StaticString, Line) -> Void = FlowWriteLog.log) {
        self.send = send
    }

    func record(_ job: StaticString, _ line: Line) {
        switch line {
        case .failed, .noRoom:
            let count = failures.withLock {
                $0 += 1
                return $0
            }
            guard count == 1 else { return }
        default:
            break
        }
        send(job, line)
    }

    func wroteBatch() {
        let count = failures.withLock { count in
            defer { count = 0 }
            return count
        }
        if count > 0 {
            send("write a batch", .recovered(count))
        }
    }

    private static func log(_ job: StaticString, _ line: Line) {
        let log = FlowStore.log
        switch line {
        case let .refused(rule):
            log.error("Refused to \(job, privacy: .public): \(rule, privacy: .public)")
        case let .invalid(rule):
            log.error("Refused to \(job, privacy: .public): \(rule, privacy: .public)")
        case let .constraint(code):
            log.error("Refused to \(job, privacy: .public) (code \(code, privacy: .public))")
        case .noRoom:
            log.error("Could not \(job, privacy: .public): NoRoom")
        case let .failed(code):
            log.error("Could not \(job, privacy: .public) (code \(code, privacy: .public))")
        case let .recovered(count):
            log.notice("Batch written after \(count, privacy: .public) failures")
        }
    }
}
