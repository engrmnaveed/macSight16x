// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import SightNet
import Testing

/// The inspector beside a row of the same connection, over the whole sample day: they are given the same record and the
/// same gaps in observing, and say the same.
struct DemoInspectionsRowTests {
    /// What the timeline is given of one connection by a moment: its records, the gaps and the watermark.
    static func line(of id: ConnectionID, inputs: [BurstGrouper.Input], lastRecordAlone: Bool) throws -> Burst {
        var records: [BurstGrouper.Input] = []
        var others: [BurstGrouper.Input] = []
        for input in inputs {
            if case let .connection(record) = input {
                if record.id == id {
                    records.append(input)
                }
            } else {
                others.append(input)
            }
        }
        let bursts = BurstGrouper.group((lastRecordAlone ? records.suffix(1) : records) + others)
            .filter { $0.connections > 0 }
        return try #require(bursts.count == 1 ? bursts.first : nil, "\(bursts.count) lines")
    }

    /// At the day's now, while the 09:40 hold waited, and as Sight opened again after the time it was not running. A
    /// row is made of the connection's last record, and of every record of it in turn, as the timeline makes one.
    @Test(arguments: [Day.now, Day.at(9, 40, 19), Day.at(7, 41, 0)], [true, false])
    func `every connection of the day reads in the inspector as in a row of it`(
        moment: Date,
        lastRecordAlone: Bool
    ) throws {
        let day = try DemoInspectionsTests.Read()
        let inputs = try Activity.make().inputs(through: moment)
        #expect(day.inspections.gaps(through: moment) == Activity.gaps(inputs))
        #expect(!day.inspections.gaps(through: moment).isEmpty)
        let watermark = DemoActivity.watermark(at: moment)
        var compared = 0
        for record in day.records {
            guard let inspection = try day.inspections.inspect(record.id, through: moment) else { continue }
            let content = try DemoInspectionsTests.content(inspection, at: moment, in: day)
            let burst = try Self.line(of: record.id, inputs: inputs, lastRecordAlone: lastRecordAlone)
            let row = try #require(ConnectionRow(burst, session: nil, context: Activity.context))
            #expect(content.path.verdict == row.verdict)
            let sent = try DemoInspectionsTests.lines(content, .sent)
            if record.hold == nil {
                #expect(sent == [row.sent.text])
            } else if moment == Day.now {
                // The held upload, over: the row and the inspector say the one fact, each in its own words.
                #expect(row.sent.text == "0 of 1.2 MB")
                #expect(sent == ["0 bytes of 1.2 MB / The upload never left this Mac."])
            } else {
                // While the hold waits the connection is open, and its count is still to come.
                #expect(row.sent.text == "Not known yet")
                #expect(sent == ["Not known yet / It tried to send 1.2 MB."])
            }
            #expect(try DemoInspectionsTests.lines(content, .received) == [row.received.text])
            // Another account's connection has a summary of its own (`../decisions.md` #62 a).
            if record.subject.account == .person {
                let sentence = Sentence.connection(burst, at: watermark, depth: .inspect, context: Activity.context)
                #expect(content.summary == sentence)
            }
            compared += 1
        }
        #expect(compared > 5)
    }
}
