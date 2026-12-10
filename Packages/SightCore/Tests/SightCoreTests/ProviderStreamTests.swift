// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

struct ProviderStreamTests {
    @Test func `a subscriber's buffer holds 8,192 events, as the stream contract sets`() {
        #expect(ProviderStream.bufferLimit == 8192)
    }
}
