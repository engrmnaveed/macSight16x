// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet

/// The two days behind the year's hours in store.md §15.10, in parts as StoredDays tells them.
/// One record at first sight and one at the end. Each hour has fresh sessions. Every other round
/// reaches this Mac. Four in five remote connections go to the same four addresses.
struct LookDay: Sendable {
    let rate: Int
    let hours: Int
    let programs: [[Subject]]
    let connections: [ConnectionID]

    init(heavy: Bool) throws {
        rate = heavy ? 10000 : 2700
        hours = heavy ? 14 : 10
        let apps = try (0 ..< (heavy ? 40 : 20)).map { try LookedDay.subject("App \($0)", isAgent: false) }
        programs = try (0 ..< hours).map { _ in
            try apps + (0 ..< (heavy ? 60 : 6)).map { try LookedDay.subject("Agent \($0)", isAgent: true) }
        }
        connections = (0 ..< rate * hours).map { _ in ConnectionID(rawValue: UUID()) }
    }

    var end: Date {
        LookedDay.start.addingTimeInterval(Double(hours * 3600))
    }

    func time(_ number: Int) -> Date {
        LookedDay.start.addingTimeInterval((Double(number) + 0.5) * 3600 / Double(rate))
    }

    var source: DaySource {
        DaySource.telling(coverage: .looks) { position, moment in
            let from = Int(position?.mark ?? 0)
            let to = min(from + 2000, connections.count)
            var inputs: [BurstGrouper.Input] = []
            inputs.reserveCapacity(2 * (to - from) + 1)
            for number in from ..< to {
                try append(number, to: &inputs)
            }
            let more = to < connections.count
            let book = LedgerBook(midnight: LookedDay.start, erased: nil, edition: 1)
            let part = LedgerInputs(
                of: book, after: position, mark: UInt64(to), inputs: inputs, .looks, hasMore: more
            )
            return DayTelling(inputs: part.read(through: more ? time(to - 1) : moment), begun: [], coverage: .looks)
        }
    }

    private func append(_ number: Int, to inputs: inout [BurstGrouper.Input]) throws {
        let hour = programs[number / rate]
        let index = number % rate
        let subject = hour[index % hour.count]
        let round = index / hour.count
        let local = round % 2 == 1
        let suffix = round % 10 == 8 ? number % 250 : (round / 2) % 4
        let address: InternetAddress = local ? .ipv4(127, 0, 0, 1) : .ipv4(203, 0, 113, UInt8(suffix + 1))
        let endpoint = Endpoint(address: address, port: local ? 8080 : 443)
        let destination = Destination(
            naming: local ? .thisMac(name: nil, port: .known(8080)) : .address(address, nameUnknown: .notCovered),
            claim: nil, category: nil, ownerKnown: false
        )
        let first = time(number)
        for closed in [false, true] {
            try inputs.append(.connection(ConnectionActivity(
                id: connections[number], subject: subject, tool: .subjectItself, destination: destination,
                remote: .known(endpoint), direction: .unknown(.notReported), bytes: .unknown(.notCovered),
                firstSeen: first, firstSeenIsStart: false, lastSeen: first,
                end: closed ? ConnectionEnd(time: first, isExact: false) : nil,
                firstContact: .init(forActor: .unknown(.notCovered), forMac: .unknown(.notCovered)),
                verdict: nil, reason: nil, hold: nil, coverage: ProviderCapabilities.sampling.coverage,
                interval: .seconds(5)
            )))
        }
    }
}
