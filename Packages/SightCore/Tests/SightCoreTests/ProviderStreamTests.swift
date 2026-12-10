// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

struct ProviderStreamTests {
    @Test func `a subscriber's buffer holds 8,192 events, as the stream contract sets`() {
        #expect(ProviderStream.bufferLimit == 8192)
    }

    @Test func `a stream reports at most 8,190 open records, so a gap, a resync and its marker fit one buffer`() {
        #expect(ProviderStream.openRecordLimit == 8190)
        #expect(ProviderStream.openRecordLimit + 2 == ProviderStream.bufferLimit)
    }
}
