// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

/// `ProcessKey` lives in SightCore so that a connection record can name its process. Its tests sit here,
/// with the process side of the seam, until SightCore's rewrite (M0-07) has landed.
struct ProcessKeyTests {
    let key = ProcessKey(pid: 4242, startMicroseconds: 1_796_000_000_250_000)

    @Test func `a key is a pid and the moment the process started`() {
        #expect(key.pid == 4242)
        #expect(key.startMicroseconds == 1_796_000_000_250_000)
        #expect(key.startDate == Date(timeIntervalSince1970: 1_796_000_000.25))
    }

    @Test func `a reused pid is a different process`() {
        let later = ProcessKey(pid: 4242, startMicroseconds: 1_796_000_100_000_000)
        #expect(key != later)
        #expect(Set([key, later]).count == 2)
    }

    @Test func `two providers that see the same process make the same key`() {
        let fromParts = ProcessKey(pid: 4242, startSeconds: 1_796_000_000, microseconds: 250_000)
        #expect(fromParts == key)
        #expect(fromParts.hashValue == key.hashValue)
        #expect([key: "seen"][fromParts] == "seen")
    }

    @Test func `start times one microsecond apart are different keys`() {
        let next = ProcessKey(pid: 4242, startSeconds: 1_796_000_000, microseconds: 250_001)
        #expect(next != key)
    }

    @Test(arguments: [Int64.max, Int64.min])
    func `a start time too large to hold is pinned, not a crash`(seconds: Int64) {
        let pinned = ProcessKey(pid: 1, startSeconds: seconds, microseconds: 999_999)
        #expect(pinned.startMicroseconds == (seconds > 0 ? Int64.max : Int64.min))
    }

    @Test func `a key survives coding unchanged`() throws {
        #expect(try Coding.throughJSON(key) == key)
        #expect(try Coding.throughPropertyList(key) == key)
    }

    @Test func `a key with its start time left out does not decode`() throws {
        var object = try Coding.object(key)
        #expect(object.removeValue(forKey: "startMicroseconds") != nil)
        #expect(throws: DecodingError.self) {
            try Coding.decode(ProcessKey.self, from: object)
        }
    }
}
