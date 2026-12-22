// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightVitals

/// A metric as `metric_series` keys it: its name, and its instance spread over four columns.
///
/// The instance text is observed and untrusted. It only ever travels as a bound argument.
struct SeriesKey: Sendable, Hashable {
    let name: String
    let kind: Int
    let index: Int64
    let text: String
    let truncated: Bool

    /// The key of a metric.
    init(_ metric: MetricID) {
        name = metric.name.text
        switch metric.instance {
        case .none:
            (kind, index, text, truncated) = (0, 0, "", false)
        case let .index(value):
            (kind, index, text, truncated) = (1, Int64(value), "", false)
        case let .named(observed):
            (kind, index, text, truncated) = (2, 0, observed.untrusted, observed.isTruncated)
        }
    }

    /// The arguments of `StoreSQL.seriesLookup`.
    var lookupArguments: StatementArguments {
        [name, kind, index, text, truncated]
    }

    /// The arguments of `StoreSQL.seriesInsert`, for a metric of a source.
    func insertArguments(source: MetricSourceID) -> StatementArguments {
        [source.text, name, kind, index, text, truncated]
    }

    /// The metric with a name and the instance stored in a row's four instance columns, or `nil` when the columns do
    /// not make sense together. The name is the caller's constant; it is never rebuilt from stored text.
    static func metric(named name: MetricName, kind: Int, index: Int64, text: String, truncated: Bool) -> MetricID? {
        switch kind {
        case 0:
            MetricID(name)
        case 1:
            Int(exactly: index).map { MetricID(name, instance: .index($0)) }
        case 2:
            ObservedString.stored(text, truncated: truncated).map { MetricID(name, instance: .named($0)) }
        default:
            nil
        }
    }
}
