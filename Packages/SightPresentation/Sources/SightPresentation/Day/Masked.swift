// SPDX-License-Identifier: Apache-2.0

import SightExplain

/// Publish the words and the edition together. Even during an observation callback a
/// getter can only give words masked with the current edition, or its own fallback.
struct Masked<Value> {
    private let value: Value?
    let edition: BrowserSessions.Edition?

    init(_ value: Value?, _ edition: BrowserSessions.Edition? = nil) {
        self.value = value
        self.edition = edition
    }

    var current: Value? {
        edition?.isCurrent == false ? nil : value
    }
}
