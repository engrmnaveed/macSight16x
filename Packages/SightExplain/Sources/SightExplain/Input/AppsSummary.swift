// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the Agents list's Apps row says (B6): how many apps were online today, how many are online now, and what they
/// talked to and sent (`ServiceTotals`, whose count of new services this row does not say). "Apps" are the programs the
/// row opens to, another account's among them (`ActorsToday.appsRow`).
///
/// It takes its figures as values and decides nothing about which apps they count: how a browser counts there is
/// decided where the figures are made (the owner's ruling of 16 December 2026, Q20). A figure that is not known or
/// is worked out is left out of the row's words, and a lower bound is said with "at least". It is not `Codable`.
public struct AppsSummary: Sendable, Equatable {
    /// How many apps were online today.
    public let apps: Figure<Int>

    /// How many of them are online now.
    public let onlineNow: Figure<Int>

    /// What they talked to and sent.
    public let totals: ServiceTotals

    /// Makes the Apps row's figures, or refuses a known count below zero, or more apps online now than apps today
    /// when both counts are exact.
    public init(apps: Figure<Int>, onlineNow: Figure<Int>, totals: ServiceTotals) throws(AgentsInputRefusal) {
        for count in [apps, onlineNow] {
            if case let .known(number) = count.value, number < 0 {
                throw .negativeCount
            }
        }
        if let all = apps.exact, let online = onlineNow.exact, online > all {
            throw .moreOnlineThanApps
        }
        self.apps = apps
        self.onlineNow = onlineNow
        self.totals = totals
    }
}

extension AppsSummary: Hashable {
    /// Hashes every figure's value and coverage, which is all `==` compares.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(apps.value)
        hasher.combine(apps.coverage)
        hasher.combine(onlineNow.value)
        hasher.combine(onlineNow.coverage)
        hasher.combine(totals)
    }
}
