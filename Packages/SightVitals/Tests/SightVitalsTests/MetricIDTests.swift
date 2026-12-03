// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals
import Testing

struct MetricIDTests {
    static let usage = MetricName(rawValue: "cpu.usage")
    static let rate = MetricName(rawValue: "network.rate.in")

    @Test func `the instance tells metrics of one name apart`() {
        let ids: Set<MetricID> = [
            MetricID(Self.usage),
            MetricID(Self.usage, instance: .index(0)),
            MetricID(Self.usage, instance: .index(1)),
            MetricID(Self.rate, instance: .named(ObservedString("en0"))),
            MetricID(Self.rate, instance: .named(ObservedString("en1"))),
        ]
        #expect(ids.count == 5)
        #expect(MetricID(Self.usage, instance: .index(1)) == MetricID(Self.usage, instance: .index(1)))
    }

    @Test(arguments: [
        MetricID(usage),
        MetricID(usage, instance: .index(3)),
        MetricID(rate, instance: .named(ObservedString("en0"))),
    ])
    func `a metric survives coding`(id: MetricID) throws {
        #expect(try Coding.throughJSON(id) == id)
        #expect(try Coding.throughPropertyList(id) == id)
    }

    @Test func `names and instances code in plain shapes`() throws {
        let core = MetricID(Self.usage, instance: .index(3))
        #expect(try Coding.json(core) == #"{"instance":{"index":3},"name":"cpu.usage"}"#)
        #expect(try Coding.json(MetricID(Self.usage)) == #"{"name":"cpu.usage"}"#)
        #expect(try Coding.json([Self.usage: Coverage.exact]) == #"{"cpu.usage":"exact"}"#)
        #expect(try Coding.json([MetricSourceID(rawValue: "cpu"): 1]) == #"{"cpu":1}"#)
    }

    @Test(arguments: [#"{"index":1,"named":{"text":"en0","truncated":false}}"#, #"{}"#, #"{"other":1}"#])
    func `an instance under no key or both keys does not decode`(text: String) {
        #expect(throws: DecodingError.self) {
            try Coding.decode(MetricInstance.self, fromJSON: text)
        }
    }

    @Test func `printing a metric never prints the name the system reported`() {
        let id = MetricID(Self.rate, instance: .named(ObservedString("secret-interface")))
        #expect(!"\(id)".contains("secret-interface"))
        #expect(!String(reflecting: id).contains("secret-interface"))
    }
}
