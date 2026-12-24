// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightSampling
@testable import SightSamplingLive
import Testing

/// A second watch of a process, beside one that is to give nothing. Nothing says that an event will not come, but the
/// system tells every watch of a process what the process does. So the test waits until this one has given the notice
/// and the other has handled what it was handed until then: a busy Mac takes longer over both.
struct WatchWitness {
    private let watch = LiveForkWatch(personUserID: LiveProcessReader.currentUserID)
    private let other: LiveForkWatch

    init(of process: ProcessKey, beside other: LiveForkWatch) throws {
        self.other = other
        if let failure = watch.watch(process).failure {
            throw LiveWait.GaveUp("the witness watches the process", "not so: \(failure.rawValue)", watch.standing)
        }
    }

    /// Waits until the witness has given a notice, which says `what`, and the other watch has handled what it was
    /// handed until then.
    func waitFor(_ notice: ForkNotice, _ what: String) async throws {
        var taken: [ForkNotice] = []
        try await eventually(what, standing: "The witness: \(watch.standing)") {
            taken += watch.takeNotices().notices
            return taken.contains(notice)
        }
        try await other.waitUntilHandled()
    }
}
