// SPDX-License-Identifier: Apache-2.0

@testable import SightFlows
import Testing

/// The pipeline looks for what is due next whenever something is over, and not only when its timer next fires.
/// The limit is a ceiling for a test that hangs, not a time the tests are held to.
@Suite(.timeLimit(.minutes(10)))
struct FlowPipelineWakeTests {
    /// Opening a run is a step of the store. What the provider restated is taken in once it is over, and nothing else
    /// happens then that would wake the pipeline: without a look of its own it would sleep until the next commit.
    @Test func `what was open before Sight started is asked about as soon as its run is open`() async throws {
        let app = MadeProcess.app(10)
        let rig = PipelineRig(app)
        rig.provider.setOpen([MadeFlow(1, app).record()])
        await rig.sink.holdOpeningRuns()
        await rig.pipeline.start()
        try await rig.eventually("Its run is being opened, and all else is done") {
            let isDone = await rig.nextDue() != nil
            let isOpening = await rig.sink.isHolding
            return isDone && isOpening
        }
        await rig.sink.release()
        try await rig.pass(1, until: "Its process was asked about") {
            await rig.pipeline.core.open.flows.count == 1
        }
        await rig.stop()
    }
}
