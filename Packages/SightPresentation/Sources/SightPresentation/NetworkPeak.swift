// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The network row's recent peak: the highest rate of each of the last 60 minutes, received plus sent.
///
/// Sixty numbers, however long the app runs. A minute's slot is reused an hour later. The peak at a time is the
/// highest of the minutes in the hour that ends then; a minute after it does not count, so a clock set back does not
/// keep a peak from the future.
struct NetworkPeak: Sendable, Equatable {
    /// How many minutes the peak looks back.
    static let minutes = 60

    private struct Slot: Sendable, Equatable {
        let minute: Int
        var rate: Double
    }

    private var slots = [Slot?](repeating: nil, count: minutes)

    /// How many minutes hold a rate.
    var minutesKept: Int {
        slots.count(where: { $0 != nil })
    }

    /// Takes a rate read at a time. A slot that holds an older minute, or one after now, is given to this minute.
    mutating func record(_ rate: Double, at time: Date, now: Date) {
        guard let minute = Self.minute(of: time), let current = Self.minute(of: now), minute <= current else { return }
        let index = Self.index(of: minute)
        switch slots[index] {
        case let slot? where slot.minute == minute:
            slots[index]?.rate = max(slot.rate, rate)
        case let slot? where slot.minute > minute && slot.minute <= current:
            // A newer minute, still in the hour that ends now, keeps its slot.
            return
        default:
            slots[index] = Slot(minute: minute, rate: rate)
        }
    }

    /// The highest rate in the hour that ends at a time, or `nil` when no minute of it has one.
    func peak(at now: Date) -> Double? {
        guard let current = Self.minute(of: now) else { return nil }
        return slots.compactMap(\.self)
            .filter { $0.minute > current - Self.minutes && $0.minute <= current }
            .map(\.rate)
            .max()
    }

    /// The minute a time falls in, counted from the reference date.
    private static func minute(of time: Date) -> Int? {
        let minute = (time.timeIntervalSinceReferenceDate / 60).rounded(.down)
        guard minute.isFinite, abs(minute) < Double(Int.max / 2) else { return nil }
        return Int(minute)
    }

    private static func index(of minute: Int) -> Int {
        (minute % minutes + minutes) % minutes
    }
}
