// SPDX-License-Identifier: Apache-2.0

import Dispatch
@testable import SightSamplingLive
import Synchronization
import Testing

/// Drive the worker and alarm in a fixed order. Recording answers and turns lets an extra one fail an assertion
/// without resuming a continuation twice or waiting on a thread.
struct SignatureChecksTests {
    @Test func `an alarm already firing when the worker cancels gives only one answer at the deadline`() {
        let clock = SigningTestClock(ringOnCancel: true)
        let checks = SignatureChecks(clock: clock, dispatch: { $0() })
        let answers = Mutex<[Int?]>([])
        checks.schedule {
            SignatureChecks.Read<Int>(
                program: .app([1]),
                work: {
                    clock.advance(.seconds(10), ringing: false)
                    return 1
                },
                answer: { result in answers.withLock { $0.append(result) } },
                returnedLate: { checks.noteLateApp() }
            )
        }
        #expect(answers.withLock { $0 } == [nil])
        #expect(checks.leftBehind.isEmpty && checks.lateApps == 1)
    }

    @Test func `a late return cannot start a third check while the second is still due to run`() throws {
        let clock = SigningTestClock()
        let turns = Mutex<[@Sendable () -> Void]>([])
        let checks = SignatureChecks(clock: clock) { start in turns.withLock { $0.append(start) } }
        let answers = Mutex<[UInt8?]>([])
        for index: UInt8 in 1 ... 3 {
            checks.schedule {
                SignatureChecks.Read<UInt8>(
                    program: .app([index]),
                    work: {
                        if index == 1 {
                            clock.advance(.seconds(10))
                        }
                        return index
                    },
                    answer: { result in answers.withLock { $0.append(result) } },
                    returnedLate: { checks.noteLateApp() }
                )
            }
        }
        for _ in 1 ... 3 {
            #expect(turns.withLock { $0.count } == 1)
            let run = try #require(turns.withLock { $0.isEmpty ? nil : $0.removeFirst() })
            run()
        }
        #expect(answers.withLock { $0 } == [nil, 2, 3])
        #expect(checks.leftBehind.isEmpty && checks.lateApps == 1)
        #expect(turns.withLock { $0.isEmpty })
    }
}
