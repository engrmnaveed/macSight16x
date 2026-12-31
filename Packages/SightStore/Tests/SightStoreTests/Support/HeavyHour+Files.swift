// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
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

    /// Search the actual octets SQLite binds, including the local address and the payload of an address key.
    /// The paths of programs that connected as the person are allowed. Their working folders are not.
    func searchFiles(at file: URL) throws {
        var forbidden = Set([Program.directory, Self.otherProgram, Self.otherProject].map { Data($0.utf8) })
        for life in lives where life.program.omitted != nil {
            for case let .known(end) in [life.first.local, life.first.remote] {
                forbidden.insert(Data(end.address.octets))
            }
            if case let .known(host) = life.first.hostName {
                forbidden.insert(Data(host.name.untrusted.utf8))
            }
        }
        try #require(forbidden.count == 3 + 3 * Omission.allCases.count)
        let folder = try TemporaryFolder()
        let size = try CrashTests.walSize(file)
        try #require(size > 0)
        let copy = try CrashTests.copy(file, walLength: size, to: folder, name: "Copy.sqlite")
        let values = Array(forbidden)
        for url in [file, copy] {
            #expect(try DatabaseFiles.copies(of: values, at: url) == 0)
        }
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
