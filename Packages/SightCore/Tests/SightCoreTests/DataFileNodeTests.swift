// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

@Suite("A value the strict reader gives back")
struct DataFileNodeTests {
    /// One value of each case, each carrying the marker wherever the case carries text.
    static func everyCase(_ marker: String) -> [DataFileNode] {
        [
            .string(marker),
            .number(marker),
            .object([DataFileMember(key: marker, value: .null)]),
            .object([DataFileMember(key: "k", value: .string(marker))]),
            .array([.string(marker), .number(marker)]),
            .bool(true),
            .null,
        ]
    }

    @Test func `no case of a value, alone or inside another value, prints the file's text`() throws {
        let marker = "marker-text-x7"
        let number = "98765432109"
        let read = try readDataFile("{\"" + marker + "\":[\"" + marker + "\"," + number + "]}", roomyLimits).get()
        var values: [Any] = Self.everyCase(marker) + Self.everyCase(number) + [read]
        values.append(DataFileMember(key: marker, value: .string(marker)))
        values.append(Optional(DataFileNode.string(marker)) as Any)
        values += [[DataFileNode.string(marker)], ["k": DataFileNode.string(marker)], (read, read)]
        values.append(Result<DataFileNode, DataFileRefusal>.success(.string(marker)))
        for value in values {
            var dumped = ""
            dump(value, to: &dumped)
            for text in ["\(value)", String(describing: value), String(reflecting: value), dumped] {
                #expect(!text.contains(marker) && !text.contains(number), "\(text)")
            }
        }
    }
}
