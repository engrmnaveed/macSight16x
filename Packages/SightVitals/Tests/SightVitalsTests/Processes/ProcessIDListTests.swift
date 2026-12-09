// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import SightVitals
import Testing

/// Sizing and filling the list of pids, with a list that changes between the two calls.
struct ProcessIDListTests {
    /// A call shaped like `proc_listpids` over a list that has `sizes[n]` pids at the n-th call. Asked with no buffer,
    /// it gives the bytes the list takes; with a buffer, it fills as many pids as fit and gives the bytes it wrote.
    final class GrowingList {
        var sizes: [Int]
        var calls = 0
        var failsAt: Int?

        init(_ sizes: [Int], failsAt: Int? = nil) {
            self.sizes = sizes
            self.failsAt = failsAt
        }

        func call(_ buffer: UnsafeMutableRawBufferPointer?) -> Int32 {
            defer { calls += 1 }
            if calls == failsAt {
                return -1
            }
            let count = sizes[min(calls, sizes.count - 1)]
            guard let buffer else { return Int32(count * 4) }
            let fits = min(count, buffer.count / 4)
            let pids = buffer.bindMemory(to: Int32.self)
            for index in 0 ..< fits {
                pids[index] = Int32(index + 1)
            }
            return Int32(fits * 4)
        }
    }

    @Test func `a list that grows a little between sizing and filling is read whole in one go`() throws {
        let list = GrowingList([100, 100 + ProcessIDList.headroom - 1])
        let pids = try #require(ProcessIDList.read(list.call))
        #expect(pids.count == 100 + ProcessIDList.headroom - 1)
        #expect(pids.first == 1)
        #expect(list.calls == 2)
    }

    @Test func `a list that fills the buffer is asked again with twice the room`() throws {
        // 100 pids at sizing, 200 when first filled: the 164 slots are full, so it is read again with 328.
        let list = GrowingList([100, 200, 200])
        let pids = try #require(ProcessIDList.read(list.call))
        #expect(pids.count == 200)
        #expect(list.calls == 3)
    }

    @Test func `a list that keeps filling the buffer is not read`() {
        let list = GrowingList([100, 1000, 2000, 4000])
        #expect(ProcessIDList.read(list.call) == nil)
        #expect(list.calls == 1 + ProcessIDList.attempts)
    }

    @Test func `a list that shrinks is read as it is now`() throws {
        let list = GrowingList([100, 40])
        #expect(try #require(ProcessIDList.read(list.call)).count == 40)
    }

    @Test func `a failed call, or an empty size, gives no list`() {
        #expect(ProcessIDList.read(GrowingList([100, 100], failsAt: 0).call) == nil)
        #expect(ProcessIDList.read(GrowingList([100, 100], failsAt: 1).call) == nil)
        #expect(ProcessIDList.read(GrowingList([0]).call) == nil)
    }
}

/// What a `proc_pidinfo` call that did not fill its buffer is taken to mean.
struct LibprocSystemFailureTests {
    @Test func `a short answer is a failure whatever errno holds`() {
        let refused: ProcessLookup<Int> = LibprocSystem.failure(returned: 12, error: EPERM)
        #expect(Self.name(refused) == "failed")
        let gone: ProcessLookup<Int> = LibprocSystem.failure(returned: 12, error: ESRCH)
        #expect(Self.name(gone) == "failed")
    }

    @Test func `a failed call is read from errno`() {
        let refused: ProcessLookup<Int> = LibprocSystem.failure(returned: 0, error: EPERM)
        #expect(Self.name(refused) == "refused")
        let gone: ProcessLookup<Int> = LibprocSystem.failure(returned: -1, error: ESRCH)
        #expect(Self.name(gone) == "gone")
        let other: ProcessLookup<Int> = LibprocSystem.failure(returned: 0, error: EINVAL)
        #expect(Self.name(other) == "failed")
    }

    static func name(_ lookup: ProcessLookup<Int>) -> String {
        switch lookup {
        case .found: "found"
        case .refused: "refused"
        case .gone: "gone"
        case .failed: "failed"
        }
    }
}
