// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// A browser that is on the list by a folder which is not called an app. The session seam names each program there by
/// its own path, the browser's too, so nothing says whose such a row is, and in doubt less is kept (store.md §15.8).
/// How its updater is found is `FlowStorePlaceLivesTests`'.
struct FlowStorePlaceFolderTests {
    private static let folder = "/opt/example/Browser"
    private static let browsers = BrowserList(
        bundlePaths: [ObservedString(folder)], signer: .team("BROWSERTEAM"), signatures: []
    )

    /// Two connections of a program in the folder, an hour apart and each to a place of its own.
    private static func flows(of program: PlaceProgram) throws -> [MadeFlow] {
        let path = FlowFact.known(ObservedString(folder + "/bin/program"))
        let made = try program.process(5001)
        let process = try FlowProcess(
            key: made.key, path: path, name: made.name, signing: made.signing, parent: made.parent,
            account: made.account
        )
        let who = try Made.attribution(of: .program(path: ObservedString(folder + "/bin/program")), process: process)
        return try [(UInt8(1), 5.0), (2, 3700)].map { number, second in
            try MadeFlow.seen(number, at: second, to: number, who).ended(at: second + 10)
        }
    }

    /// How many connections, contacts, minutes and hours say where.
    private static func sayWhere(_ fixture: FlowStoreFixture) async throws -> [Int] {
        var counts: [Int] = []
        for rows in [
            "flow WHERE destination IS NOT 1", "contact", "flow_minute WHERE destination IS NOT 1",
            "flow_hour WHERE class <> 3",
        ] {
            try await counts.append(fixture.number("SELECT count(*) FROM \(rows)"))
        }
        return counts
    }

    /// The person made it their default browser after they had not used it for a month. The connections went by their
    /// age, and the contacts with them. The minutes stay a day longer and the hours a year.
    @Test(arguments: [(30.5, 2), (60, 0)] as [(Double, Int)])
    func `what its connections left goes though they are gone by their age`(days: Double, minutes: Int) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open(Self.flows(of: .own))
        try await fixture.runDay(at: 4000)
        let joined = 4000 + days * FlowStoreFixture.day
        try await fixture.measureAges(from: joined - FlowStoreFixture.day)
        try await fixture.runDay(at: joined)
        #expect(try await Self.sayWhere(fixture) == [0, 0, minutes, 2])
        try await fixture.store.scrubFarEnds(of: Self.browsers)
        #expect(try await Self.sayWhere(fixture) == [0, 0, 0, 0])
        #expect(try await fixture.number("SELECT count(*) FROM destination") == 1)
    }

    /// The price of it, which somebody's program in an app does not pay.
    @Test func `somebody's program there keeps only what its stored connections show`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flows = try Self.flows(of: .planted)
        try await fixture.open(flows)
        try await fixture.rollOnly()
        try await fixture.forget([flows[0]])
        #expect(try await Self.sayWhere(fixture) == [1, 2, 2, 2])
        #expect(try await fixture.store.scrubFarEnds(of: Self.browsers).connections == 0)
        #expect(try await Self.sayWhere(fixture) == [1, 1, 1, 1])
        #expect(try await fixture.store.scrubFarEnds(of: Self.browsers).compaction == .notOwed)
    }
}
