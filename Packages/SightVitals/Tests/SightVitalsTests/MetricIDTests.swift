// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals
import Testing

struct MetricIDTests {
    static let usage = MetricName("cpu.usage")
    static let rate = MetricName("network.rate.in")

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
        #expect(try Coding.json(Self.usage) == #""cpu.usage""#)
        #expect(try Coding.json(MetricSourceID("cpu")) == #""cpu""#)
    }

    @Test func `names are made from our own constants, and decode back`() throws {
        let fromStatic = MetricName("cpu.usage")
        let fromLiteral: MetricName = "cpu.usage"
        #expect(fromStatic == fromLiteral)
        #expect(fromStatic.text == "cpu.usage")
        #expect(try Coding.decode(MetricName.self, fromJSON: #""cpu.usage""#) == fromStatic)
        let source: MetricSourceID = "cpu"
        #expect(source == MetricSourceID("cpu"))
        #expect(try Coding.decode(MetricSourceID.self, fromJSON: #""cpu""#) == source)
    }

    /// The readings a source returns are keyed by a metric, which is not text, so they code as a flat list of keys
    /// and values. This pins that shape.
    @Test func `readings code as a flat list of metrics and readings`() throws {
        let one: MetricReadings = [MetricID(Self.usage): .known(0.5)]
        #expect(try Coding.json(one) == #"[{"name":"cpu.usage"},{"known":0.5}]"#)
        let several: MetricReadings = [
            MetricID(Self.usage): .known(0.5),
            MetricID(Self.usage, instance: .index(0)): .unknown(.notReported),
            MetricID(Self.rate, instance: .named(ObservedString("en0"))): .known(1200),
        ]
        #expect(try Coding.throughJSON(several) == several)
        #expect(try Coding.throughPropertyList(several) == several)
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
