// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The latest moment of each kind of activity in one session.
///
/// A kind is `.unknown(.notCovered)` while no source feeds it, `.known(nil)` while a source feeds it and has seen
/// nothing, and `.known(moment)` once it has. Not covered is a different statement from quiet, so one never stands in
/// for the other (architecture §16.3).
public struct SessionActivity: Sendable, Hashable {
    private var latestByKind: [ActivityKind: Observed<Date?>]

    /// Makes the record of a session whose sources feed exactly `kinds`.
    public init(covering kinds: Set<ActivityKind>) {
        latestByKind = Dictionary(
            uniqueKeysWithValues: ActivityKind.allCases.map { kind in
                (kind, kinds.contains(kind) ? Observed<Date?>.known(nil) : .unknown(.notCovered))
            }
        )
    }

    /// The latest moment of `kind`, or why there is none to give.
    public func latest(_ kind: ActivityKind) -> Observed<Date?> {
        latestByKind[kind] ?? .unknown(.notCovered)
    }

    /// Records that a source now feeds `kind`. What was noted of it stays.
    public mutating func cover(_ kind: ActivityKind) {
        if case .unknown = latest(kind) {
            latestByKind[kind] = .known(nil)
        }
    }

    /// Notes evidence. The latest moment of its kind is kept, so an older moment never moves it back. Evidence of a
    /// kind makes that kind covered.
    public mutating func note(_ evidence: ActivityEvidence) {
        if case let .known(.some(latest)) = latest(evidence.kind), latest >= evidence.moment {
            return
        }
        latestByKind[evidence.kind] = .known(evidence.moment)
    }

    /// Whether some covered kind can tell a working agent from a waiting one (`ActivityKind.tellsWorkingFromWaiting`).
    var canTellWorkingFromWaiting: Bool {
        ActivityKind.allCases.contains { $0.tellsWorkingFromWaiting && latest($0).isKnown }
    }

    /// The latest moment of any covered kind, or `nil` if none has been noted.
    var latestMoment: Date? {
        ActivityKind.allCases.compactMap { kind -> Date? in
            if case let .known(.some(moment)) = latest(kind) {
                moment
            } else {
                nil
            }
        }.max()
    }
}
