// SPDX-License-Identifier: Apache-2.0

import SightVitals
import Testing

struct MemoryMetricTests {
    @Test func `every name is unique, lowercase and dotted, and starts with the source's identifier`() {
        let names = MemoryMetric.all.map(\.text)
        #expect(names.count == 10)
        #expect(Set(names).count == names.count)
        for name in names {
            #expect(name.hasPrefix("memory."), "\(name)")
            #expect(name == name.lowercased(), "\(name)")
            #expect(name.allSatisfy { $0.isLetter || $0 == "." }, "\(name)")
        }
    }

    @Test func `the source's identifier is memory`() {
        #expect(MemorySource().id == "memory")
    }
}
