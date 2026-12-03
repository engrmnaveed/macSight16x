// SPDX-License-Identifier: Apache-2.0

import SightPolicy
import Testing

struct SightPolicyModuleTests {
    @Test func `name matches the module`() {
        #expect(String(reflecting: SightPolicyModule.self) == "\(SightPolicyModule.name).SightPolicyModule")
    }
}
