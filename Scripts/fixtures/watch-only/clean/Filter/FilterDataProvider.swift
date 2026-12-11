// SPDX-License-Identifier: Apache-2.0

// The filter of a clean spike for Scripts/check-watch-only: everything here must be accepted, names that only start
// like a refused one included. This file is never built: no target or package includes Scripts/fixtures.

import NetworkExtension

final class FilterDataProvider: NEFilterDataProvider {
    override func handleNewFlow(_: NEFilterFlow) -> NEFilterNewFlowVerdict {
        // Names that start like refused ones, and are not them.
        let dropped = [1, 2, 3].dropFirst().dropLast().count
        let paused = dropped == 0
        let updated = paused ? 1 : 2
        let remediation = updated + 1
        let name = "text".dropLast(remediation)
        _ = name
        let verdict = NEFilterNewFlowVerdict.allow()
        verdict.shouldReport = true
        return verdict
    }

    override func handleInboundData(
        from _: NEFilterFlow, readBytesStartOffset _: Int, readBytes _: Data
    ) -> NEFilterDataVerdict {
        .allow()
    }
}

/// A fixed enumeration declares the raw value initializer, and does not call it with its label.
enum Tag: String {
    case first
    var text: String {
        rawValue
    }
}

struct Unit: RawRepresentable {
    let rawValue: Int
    init?(rawValue: Int) {
        self.rawValue = rawValue
    }
}

func rules() -> NEFilterSettings {
    NEFilterSettings(rules: [], defaultAction: .filterData)
}
