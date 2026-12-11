// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// The second review's probe of a verdict made with the bare initializer, as the whole of a callback's answer. It
// typechecks against the macOS SDK; the initializer's result is no verdict the system gave, and what it does is not
// documented. Each line that holds a refused name is marked with the rule that must report it. This file is never
// built: no target or package includes Scripts/fixtures.

import NetworkExtension

final class Bare: NEFilterDataProvider {
    override func handleNewFlow(_: NEFilterFlow) -> NEFilterNewFlowVerdict {
        .init() // expect: forge
    }

    override func handleOutboundData(
        from _: NEFilterFlow, readBytesStartOffset _: Int, readBytes _: Data
    ) -> NEFilterDataVerdict {
        .init() // expect: forge
    }
}
