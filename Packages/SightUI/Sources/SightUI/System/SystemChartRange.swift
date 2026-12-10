// SPDX-License-Identifier: Apache-2.0

public extension ChartRange {
    /// The range the toolbar's control chose, as a chart takes it: 1 h, 24 h, 7 d and 30 d are the same four lengths.
    init(_ range: SystemRange) {
        switch range {
        case .hour: self = .lastHour
        case .day: self = .last24Hours
        case .week: self = .last7Days
        case .month: self = .last30Days
        }
    }
}
