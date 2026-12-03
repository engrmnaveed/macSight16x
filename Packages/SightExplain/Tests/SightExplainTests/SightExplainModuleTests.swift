// SPDX-License-Identifier: Apache-2.0

import SightExplain
import Testing

struct SightExplainModuleTests {
    @Test func `name matches the module`() {
        #expect(String(reflecting: SightExplainModule.self) == "\(SightExplainModule.name).SightExplainModule")
    }
}
