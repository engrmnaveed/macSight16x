// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightSampling
@testable import SightSamplingLive
import Testing

/// How the live descriptor list's room is sized and when the list is cut, on a made-up list call: no process is read.
struct DescriptorListingTests {
    static let stride = MemoryLayout<proc_fdinfo>.stride
    static let headroom = LiveSocketCalls.headroom

    /// Lists on a made-up call that estimates `estimate` descriptors, then lists descriptors 3 to `count + 2`, as many
    /// as fit the room it is given, every other one a socket. Returns the result and the room of each read.
    static func listing(
        _ count: Int,
        estimate: Int,
        limit: Int
    ) -> (Result<DescriptorList, ReadFailure>, rooms: [Int]) {
        var rooms: [Int] = []
        let result = LiveSocketCalls.descriptors(limit: limit) { buffer in
            guard let base = buffer.baseAddress else { return .success(estimate * stride) }
            let room = buffer.count / stride
            rooms.append(room)
            let written = min(room, count)
            for index in 0 ..< written {
                let type = index.isMultiple(of: 2) ? PROX_FDTYPE_SOCKET : PROX_FDTYPE_VNODE
                let record = proc_fdinfo(proc_fd: Int32(index + 3), proc_fdtype: UInt32(type))
                base.storeBytes(of: record, toByteOffset: index * stride, as: proc_fdinfo.self)
            }
            return .success(written * stride)
        }
        return (result, rooms)
    }

    /// The socket descriptors among the first `count` the made-up call lists.
    static func sockets(_ count: Int) -> [Int32] {
        (0 ..< count).filter { $0.isMultiple(of: 2) }.map { Int32($0 + 3) }
    }

    @Test func `a list that fills every room it is given is cut, never whole`() throws {
        // The process opened descriptors past the room the estimate gave, and past twice that.
        let (result, rooms) = Self.listing(1000, estimate: 10, limit: 16384)
        let list = try result.get()
        #expect(!list.isComplete)
        #expect(rooms == [10 + Self.headroom, 2 * (10 + Self.headroom)])
        #expect(list.sockets == Self.sockets(rooms.last ?? 0))
    }

    @Test func `a list that fills the room its limit allows is cut at once, never read again`() throws {
        let (result, rooms) = Self.listing(1000, estimate: 900, limit: 64)
        let list = try result.get()
        #expect(!list.isComplete)
        #expect(rooms == [64])
        #expect(list.sockets == Self.sockets(64))
    }

    @Test func `a list that fits its room is whole; one that fills it is read once more with twice the room`() {
        let (fits, first) = Self.listing(20, estimate: 20, limit: 16384)
        #expect(fits == .success(DescriptorList(sockets: Self.sockets(20), isComplete: true)))
        #expect(first == [20 + Self.headroom])
        let (grew, rooms) = Self.listing(50, estimate: 10, limit: 16384)
        #expect(grew == .success(DescriptorList(sockets: Self.sockets(50), isComplete: true)))
        #expect(rooms == [42, 84])
        // Only sockets are kept: every other descriptor the made-up call lists is a file.
        #expect((try? grew.get())?.sockets.count == 25)
    }

    @Test func `a list call that fails says why, whether it fails sizing the list or reading it`() {
        for failure in ReadFailure.allCases {
            #expect(LiveSocketCalls.descriptors(limit: 100) { _ in .failure(failure) } == .failure(failure))
            let reading = LiveSocketCalls.descriptors(limit: 100) { buffer in
                buffer.baseAddress == nil ? .success(10 * Self.stride) : .failure(failure)
            }
            #expect(reading == .failure(failure))
        }
    }
}
