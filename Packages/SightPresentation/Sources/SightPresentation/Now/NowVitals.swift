// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI

/// The vitals along the bottom of the Now page (B1): Glance's own strip (`GlanceReadings`), and the minute that each
/// tile's line covers. They change each second, so they come apart from the page.
public struct NowVitals: Sendable, Hashable {
    /// The tiles, left to right.
    public let tiles: [GlanceVitalsTile]

    /// The moment they show.
    public let now: Date

    /// The stretch of time that each tile's line covers: the minute before now, as in Glance.
    public var window: DateInterval {
        DateInterval(start: now.addingTimeInterval(-GlanceVitalsModel.sparklineSpan), end: now)
    }

    /// The tiles before anything was read. Each says that it was not read yet, at the size it will have, so that
    /// nothing moves as the first readings come.
    static func notRead(at moment: Date) -> NowVitals {
        func metric(_ unit: VitalUnit) -> VitalMetric {
            VitalMetric(unit: unit, availability: .notAnsweredYet, series: .empty)
        }
        return NowVitals(
            tiles: [
                GlanceVitalsTile(kind: .cpu, content: .single(metric(.fraction))),
                GlanceVitalsTile(kind: .memory, content: .single(metric(.fraction))),
                GlanceVitalsTile(kind: .network, content: .receivedAndSent(
                    received: metric(.bytesPerSecond), sent: metric(.bytesPerSecond)
                )),
                GlanceVitalsTile(kind: .battery, content: .single(metric(.fraction))),
            ],
            now: moment
        )
    }
}
