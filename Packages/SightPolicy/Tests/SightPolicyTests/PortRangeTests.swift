// SPDX-License-Identifier: Apache-2.0

import SightPolicy
import Testing

@Suite("Port ranges")
struct PortRangeTests {
    @Test func `a range covers its ports, both ends included`() throws {
        let range = try PortRange(8000, 8080)
        #expect(!range.contains(7999))
        #expect(range.contains(8000))
        #expect(range.contains(8080))
        #expect(!range.contains(8081))
        #expect(PortRange(443).contains(443))
        #expect(!PortRange(443).contains(444))
    }

    @Test func `a range whose lowest port is above its highest is refused`() throws {
        #expect(throws: ModelRefusal.portsOutOfOrder) { try PortRange(8081, 8080) }
        #expect(throws: (any Error).self) {
            try Coding.decode(PortRange.self, json: #"{"lowest":8081,"highest":8080}"#)
        }
        #expect(try Coding.throughJSON(PortRange(1, 65535)) == PortRange(1, 65535))
    }
}
