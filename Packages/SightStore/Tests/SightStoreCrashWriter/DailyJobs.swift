// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet
import SightStore

/// The connection history's jobs, one simulated day after another, over a history that is there already.
struct DailyJobs {
    let store: FlowStore

    init(_ url: URL) async throws {
        store = try await FlowStore(
            database: SightDatabase.open(at: url),
            classifier: DestinationClassifier(.listingNothing(suffixes: .notRead))
        )
        try await store.scrubFarEnds(of: .init(
            own: [], defaultBrowser: [], added: [],
            signaturesOf: .init(
                bundledBytes: [], compiledDigest: StoreDigests.agents, accepted: .init(),
                bundledBrowsers: [
                    .init(teamIdentifier: nil, signingIdentifier: "test.unrelated", programName: "Unrelated"),
                ]
            )
        ))
    }

    /// Runs the jobs as the app does, once a minute, for the first minutes of each day. The last day's go on until the
    /// writer is killed.
    func run(from day: Int64, through last: Int64) async throws {
        var day = day
        while true {
            FileHandle.standardOutput.write(Data("intends \(day)\n".utf8))
            for minute in 0 ..< 20 {
                try await store.runJobs(at: Date(timeIntervalSince1970: Double(day) + Double(minute) * 60))
            }
            FileHandle.standardOutput.write(Data("committed \(day)\n".utf8))
            day = min(day + 86400, last)
        }
    }
}
