// SPDX-License-Identifier: Apache-2.0

import Foundation

extension ProcessTableState {
    /// The moment an event is at, by the table's clock; none for a marker.
    static func moment(of event: ProcessEvent) -> Date? {
        switch event {
        case let .appeared(process), let .changed(process): process.lastSeen
        case let .exited(process): process.exit?.time ?? process.lastSeen
        case let .gap(gap): gap.to
        case let .firstPassEnded(moment): moment
        case .resynchronized: nil
        }
    }
}
