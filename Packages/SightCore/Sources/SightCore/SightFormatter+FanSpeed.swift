// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension SightFormatter {
    /// The fastest a fan is believed to turn, in revolutions per minute. A figure above it is not a speed and is not
    /// shown.
    static let fanSpeedLimit = 10000.0

    /// Whether a figure in revolutions per minute can be a fan's speed: finite, not below none, and at most
    /// `fanSpeedLimit`.
    static func isPlausibleFanSpeed(_ revolutions: Double) -> Bool {
        (0 ... fanSpeedLimit).contains(revolutions)
    }

    /// A fan's speed in revolutions per minute: 2350 reads "2,350 rpm" (copy guide §7).
    ///
    /// A fan that stands still reads "Off", as fans do while the Mac is cool, and never "0 rpm" or "-0 rpm": a speed
    /// read as negative zero is none too. A speed above none that rounds to none reads "<1 rpm". One that cannot be
    /// right gives the placeholder.
    func fanSpeed(revolutionsPerMinute speed: Double) -> String {
        guard let whole = wholeRevolutions(speed) else { return Self.placeholder }
        if speed == 0 {
            return "Off"
        }
        return whole < 1 ? "<\(integer(1)) rpm" : "\(integer(whole)) rpm"
    }

    /// `fanSpeed(revolutionsPerMinute:)` as VoiceOver reads it: "2,350 revolutions per minute", "off".
    func spokenFanSpeed(revolutionsPerMinute speed: Double) -> String {
        guard let whole = wholeRevolutions(speed) else { return Self.placeholder }
        if speed == 0 {
            return "off"
        }
        if whole < 1 {
            return "less than \(integer(1)) revolution per minute"
        }
        return "\(integer(whole)) \(whole == 1 ? "revolution" : "revolutions") per minute"
    }
}

extension SightFormatter {
    /// A speed in whole revolutions, rounded halves up, or `nil` when it cannot be right.
    private func wholeRevolutions(_ speed: Double) -> Int64? {
        guard Self.isPlausibleFanSpeed(speed) else { return nil }
        return Int64(exactly: speed.rounded(.toNearestOrAwayFromZero))
    }
}
