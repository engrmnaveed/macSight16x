// SPDX-License-Identifier: Apache-2.0

import SightDemo
import SightUI

@MainActor
extension WindowDay {
    /// The day the main window shows: demo mode's sample day, as its observer saw it, or with none a live day, which
    /// version 1.0 sees by looks alone (docs/engineering/views.md §7.9).
    init(sample: DemoDay?) {
        self = switch sample?.observer {
        case .everything: .seenInFull
        case .sampler, nil: .ofLooks
        }
    }
}
