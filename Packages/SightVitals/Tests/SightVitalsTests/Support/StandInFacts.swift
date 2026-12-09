// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals

/// Facts of the stand-in source named "facts". Its label is observed text, made up.
struct StandInFacts: VitalsFacts {
    static var source: MetricSourceID {
        "facts"
    }

    let label: ObservedString
    let count: Int

    init(count: Int, label: String = "Made-up Label") {
        self.label = ObservedString(label)
        self.count = count
    }
}

/// Another kind of facts for the same source, which it never gives.
struct OtherStandInFacts: VitalsFacts {
    static var source: MetricSourceID {
        "facts"
    }

    let count: Int
}

/// Facts that claim another source than the one that read them.
struct ElsewhereFacts: VitalsFacts {
    static var source: MetricSourceID {
        "elsewhere"
    }

    let count: Int
}
