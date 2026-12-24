// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// What the store must have of the agents' sessions once such an afternoon is over.
extension PipelineAfternoon {
    /// Where a session connects is stored only where the session's own row says that it is no browser's, and names the
    /// program that ran when the connection was made. A far end is left out for no other reason than the second.
    func checkSessions(_ records: [ConnectionID: FlowRecord]) {
        var ofAnotherCopy = 0
        for flow in flows {
            guard let record = records[flow.id], let program = record.attribution.rootProgram,
                  let copy = copies[flow.id]
            else { continue }
            let isSame = program.path == FlowFact(copy)
            ofAnotherCopy += isSame ? 0 : 1
            if !record.facts.isFarEndNotKept {
                #expect(PipelineProgram.browsers.standing(of: program) == .notABrowser)
                #expect(isSame, "the row has another program than the connection's session had")
            }
        }
        #expect(leftOut <= ofAnotherCopy)
    }

    /// The longer list, whichever was in use last, clears what is a browser's by it, and nothing else. A program that
    /// only its signature shows to be one, too late for the pipeline, may be found by it now. Gives how many of an
    /// agent's connections had a place to lose.
    @discardableResult
    func checkClearing(of store: FlowStore, _ records: [ConnectionID: FlowRecord]) async throws -> Int {
        try await store.scrubFarEnds(of: Self.longerList)
        let left = try await bench(over: store).records()
        var cleared = 0
        for flow in flows {
            guard let program = programs[flow.process], let record = records[flow.id] else { continue }
            let isLeft = left[flow.id]?.facts.remote == record.facts.remote
            if isLaterBrowser(program) {
                cleared += isLeft || program.session == nil ? 0 : 1
                #expect(left[flow.id]?.facts.remote == .unknown(.notKept))
            } else {
                #expect(isLeft || program.isBrowser)
            }
        }
        return cleared
    }

    /// Whether it is the app that the longer list adds, or connects for the agent whose program is in it.
    private func isLaterBrowser(_ program: PipelineProgram) -> Bool {
        guard program.session != nil else { return program.bundle == Self.laterBrowser }
        guard case let .known(path) = program.rootProgram.path else { return false }
        return path.untrusted.hasPrefix(Self.laterBrowser + "/")
    }
}
