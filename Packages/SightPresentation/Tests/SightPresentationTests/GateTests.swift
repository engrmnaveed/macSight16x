// SPDX-License-Identifier: Apache-2.0

import Testing

/// The gate that tests hold a read at. A test that waits for a read which nobody lets through has to fail, and not to
/// hold up the run for good.
@Suite(.hangCeiling)
struct GateTests {
    /// The wait here ends with the test's own limit, so that this test cannot hang where the gate does.
    @Test func `a call that nobody lets through goes on in the end, and so does each one after it`() async {
        let gate = Gate(opensAfter: .milliseconds(10))
        let (calls, passed) = AsyncStream<Void>.makeStream()
        Task {
            await gate.pass()
            await gate.pass()
            passed.yield()
            passed.finish()
        }
        var hasPassed = false
        for await _ in calls {
            hasPassed = true
        }
        #expect(hasPassed)
    }
}
