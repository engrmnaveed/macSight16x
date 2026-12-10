// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightSampling
@testable import SightSamplingLive
import Testing

/// How the live list's room is sized and when the list is cut, on a made-up list call: no process is read.
struct ProcessListingTests {
    static let stride = MemoryLayout<Int32>.stride

    /// Lists on a made-up call that estimates `estimate` pids, then lists pids 1 to `count`, as many as fit the room
    /// it is given. Returns the result and the room of each read.
    static func listing(_ count: Int, estimate: Int, limit: Int?) -> (Result<PIDList, ReadFailure>, rooms: [Int]) {
        var rooms: [Int] = []
        let result = LiveProcessCalls.listing(limit: limit) { buffer in
            guard let base = buffer.baseAddress else { return .success(estimate * stride) }
            let room = buffer.count / stride
            rooms.append(room)
            let written = min(room, count)
            for index in 0 ..< written {
                base.storeBytes(of: Int32(index + 1), toByteOffset: index * stride, as: Int32.self)
            }
            return .success(written * stride)
        }
        return (result, rooms)
    }

    @Test func `a list that fills every room it is given is cut, never whole`() throws {
        // The list grew past the room the system's limit and the estimate gave, and past twice that.
        let (result, rooms) = Self.listing(10000, estimate: 0, limit: 100)
        let list = try result.get()
        #expect(!list.isComplete)
        #expect(rooms == [100 + LiveProcessCalls.headroom, 2 * (100 + LiveProcessCalls.headroom)])
        #expect(list.pids.count == rooms.last)
    }

    @Test func `a list that fits its room is whole; one that fills it is read once more with twice the room`() {
        let (fits, first) = Self.listing(50, estimate: 50, limit: 100)
        #expect(fits == .success(PIDList(pids: Array(1 ... 50), isComplete: true)))
        #expect(first == [100 + LiveProcessCalls.headroom])
        let (grew, rooms) = Self.listing(170, estimate: 10, limit: 100)
        #expect(grew == .success(PIDList(pids: Array(1 ... 170), isComplete: true)))
        #expect(rooms == [164, 328])
        // With no limit read, the room is the estimate's.
        let (estimated, room) = Self.listing(170, estimate: 200, limit: nil)
        #expect(estimated == .success(PIDList(pids: Array(1 ... 170), isComplete: true)))
        #expect(room == [200 + LiveProcessCalls.headroom])
    }

    @Test func `a list call that fails says why`() {
        for failure in ReadFailure.allCases {
            #expect(LiveProcessCalls.listing(limit: 100) { _ in .failure(failure) } == .failure(failure))
        }
    }
}
