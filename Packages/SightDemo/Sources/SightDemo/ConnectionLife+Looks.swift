// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet

extension ConnectionLife {
    /// What a provider that looks every `interval` seconds from the day's start tells of the connection until `now`,
    /// in order: that it was there at the first look that found it, that it still was at each later one, and that it
    /// was gone at the look after the last. Nothing, for one that came and went between two looks.
    ///
    /// Such a provider reads an address and a port and nothing else (`ProviderCapabilities.sampling`), so its records
    /// have no name and no count, and their times are sightings: the first is no start, and the end is when the
    /// connection was found gone.
    func sightings(from dayStart: Date, every interval: Int, until now: Date) -> [Timed<ConnectionEvent>] {
        /// The whole seconds from the day's start to a time: the sample day is told in them, and so are the looks.
        func second(_ time: Date) -> Int {
            Int(time.timeIntervalSince(dayStart).rounded())
        }
        func look(notBefore time: Date) -> Int {
            (second(time) + interval - 1) / interval * interval
        }
        func date(_ second: Int) -> Date {
            dayStart.addingTimeInterval(TimeInterval(second))
        }
        let first = look(notBefore: final.firstSeen)
        // At its last moment a connection is over, so the first look not before that finds it gone.
        let gone = final.end.map { look(notBefore: $0.time) }
        let latest = second(now) / interval * interval
        let last = min(gone.map { $0 - interval } ?? latest, latest)
        guard first <= last else { return [] }

        var record = final
        (record.hostName, record.bytes) = (.unknown(.notCovered), .unknown(.notCovered))
        (record.firstSeen, record.firstSeenIsStart, record.end) = (date(first), false, nil)
        var told: [Timed<ConnectionEvent>] = stride(from: first, through: last, by: interval).map { look in
            record.lastSeen = date(look)
            return Timed(time: date(look), event: look == first ? .appeared(record) : .updated(record))
        }
        if let gone, date(gone) <= now {
            record.end = ConnectionEnd(time: date(gone), isExact: false)
            told.append(Timed(time: date(gone), event: .ended(record)))
        }
        return told
    }
}
