// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import SightFlows
import SightNet
import Testing

extension HeavyHour {
    /// Neither a session of another login nor its program or project may go to disk.
    private static let otherProgram = "/opt/example/bin/hour-other-login"
    private static let otherProject = "hour-other-private-project"

    static func otherLogin(at second: Int) -> AgentSession {
        let program = SessionRootProgram(
            path: .known(ObservedString(otherProgram)), signing: .known(Made.rootSigning)
        )
        var session = SampleDaySession(Made.root(5000), program, project: otherProject, midnight: Made.time(0))!
            .seen(at: StoreBench.streamTime(Double(second)))
        session.owner = .known(502)
        return session
    }

    /// Judge every opening before the store can put it right, by the list in force when it leaves the pipeline.
    func check(_ batch: FlowBatch, afterChange: Bool) throws {
        for case let .opened(opening) in batch.changes {
            let facts = opening.facts
            let offset = try #require(index[facts.connection])
            let life = lives[offset]
            #expect(life.matchesPlace(facts, opening.destination, afterChange: afterChange), "opening \(offset + 1)")
        }
    }

    enum Stage { case beforeRestart, beforeChange, rebuilt, finished }

    /// Search the actual octets SQLite binds, including the local address and the payload of an address key.
    /// The paths of programs that connected as the person are allowed. Their working folders are not.
    func searchFiles(at file: URL, _ stage: Stage) throws {
        var forbidden = Set([Program.directory, Self.otherProgram, Self.otherProject].map { Data($0.utf8) })
        var later = Set<Data>()
        for life in lives {
            guard let omission = life.program.omitted else { continue }
            // The late copy's place was written before its signature arrived. The restart rebuilds those files.
            if stage == .beforeRestart, omission == .signedAfterEnd {
                continue
            }
            var markers: [Data] = []
            for case let .known(end) in [life.first.local, life.first.remote] {
                markers.append(Data(end.address.octets))
            }
            if case let .known(host) = life.first.hostName {
                markers.append(Data(host.name.untrusted.utf8))
            }
            if omission.joinsLater {
                later.formUnion(markers)
            } else {
                forbidden.formUnion(markers)
            }
        }
        let cases = Omission.allCases.count - (stage == .beforeRestart ? 1 : 0)
        try #require(later.count == 6 && forbidden.union(later).count == 3 + 3 * cases)
        if stage == .beforeRestart || stage == .beforeChange {
            for marker in later {
                #expect(try DatabaseFiles.copies(of: [marker], at: file) > 0)
            }
        } else {
            forbidden.formUnion(later)
        }
        let values = Array(forbidden)
        #expect(try DatabaseFiles.copies(of: values, at: file) == 0)
        guard stage == .finished else { return }
        try Self.checkCopy(of: file, for: values)
    }

    private static func checkCopy(of file: URL, for values: [Data]) throws {
        let folder = try TemporaryFolder()
        let size = try CrashTests.walSize(file)
        try #require(size > 0)
        let copy = try CrashTests.copy(file, walLength: size, to: folder, name: "Copy.sqlite")
        #expect(try DatabaseFiles.copies(of: values, at: copy) == 0)
        // Plant the same values in the copied log alone. Nothing ever opens this copy as a database.
        let log = try FileHandle(forWritingTo: URL(filePath: copy.path(percentEncoded: false) + "-wal"))
        defer { try? log.close() }
        try log.seekToEnd()
        for value in values {
            try log.write(contentsOf: value)
        }
        #expect(try DatabaseFiles.copies(of: values, at: copy) == values.count)
    }
}
