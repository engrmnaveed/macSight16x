// SPDX-License-Identifier: Apache-2.0

@testable import SightFlows
import SightNet
import Testing

struct FlowLimitsTests {
    /// A session is told to have started by the same wait (`SessionBeginnings` in SightExplain), so the two may not
    /// part: whoever changes how long a connection is held changes the wait.
    @Test func `a connection is held for as long as a signature may take, three looks in the background`() throws {
        #expect(FlowLimits().hold == FlowPipeline.signatureWait)
        #expect(try FlowPipeline.signatureWait == #require(ProviderCapabilities.sampling.interval) * 3)
    }
}
