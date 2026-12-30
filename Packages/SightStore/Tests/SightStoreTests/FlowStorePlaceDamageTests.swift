// SPDX-License-Identifier: Apache-2.0

import SightFlows
@testable import SightStore
import Testing

/// What a clearing does where a row is damaged and the browser's place has a known signer (store.md §15.8). There a
/// signature decides, so damage to one could hide a browser. It hides none: all that is cleared without the damage is
/// cleared with it. And it costs nobody but the damaged process itself its places.
struct FlowStorePlaceDamageTests {
    /// A process of the made-up store.
    struct Process {
        let program: PlaceProgram
        let name: PlaceProgram.Name

        init(_ program: PlaceProgram, as name: PlaceProgram.Name) {
            (self.program, self.name) = (program, name)
        }
    }

    /// Two of each program that keeps its places in the browser or under its name, so that one of them can be damaged.
    private static let processes = [
        Process(.planted, as: .itself), Process(.planted, as: .itself),
        Process(.planted, as: .app), Process(.planted, as: .app),
        Process(.tool, as: .app), Process(.tool, as: .app),
        Process(.tool, as: .itself), Process(.updater, as: .itself),
        Process(.own, as: .app), Process(.own, as: .system), Process(.unread, as: .app),
    ]

    private static let ofSignatures = [
        "signing_id_truncated = 2", "team_id_truncated = 2", "platform = 2", "ad_hoc = 2", "ad_hoc = -1",
        "validity = 9", "signing_none = 2",
    ]
    private static let ofPaths = ["path_truncated = 1", "path_truncated = 2", "path_truncated = -1"]

    /// Whether the damage costs a process its places. One whose signature is damaged counts as unread, and in the
    /// browser's place or under its name no unread one keeps any. A path that may have been cut is still in the place
    /// or not, by all that is there of it.
    private static func isCostly(_ change: String, for process: Process) -> Bool {
        ofSignatures.contains(change) && (process.program == .planted || process.name == .app)
    }

    /// A store in which each connected once, with its number for its process.
    private static func stored(_ processes: [Process]) async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open(processes.enumerated().map { index, process in
            let number = UInt8(index + 1)
            let who = try process.program.attribution(as: process.name, 5000 + Int32(index))
            return try MadeFlow.seen(number, at: Double(number), to: number, who)
        })
        return fixture
    }

    /// The processes whose connections say no more where they went.
    private static func cleared(_ fixture: FlowStoreFixture) async throws -> [Int] {
        try await fixture.rows("""
        SELECT process.pid - 5000 FROM flow JOIN process ON process.id = flow.process WHERE flow.destination = 1
        ORDER BY 1
        """).compactMap { $0.first.flatMap { Int($0) } }
    }

    @Test(.serialized, arguments: ofSignatures + ofPaths + ["name_truncated = 2"], processes.indices)
    func `damage in a browser's place hides no browser, and costs one process at the most`(
        change: String, damaged: Int
    ) async throws {
        let fixture = try await Self.stored(Self.processes)
        try await fixture.damage("UPDATE process SET \(change) WHERE pid = \(5000 + damaged)")
        try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers)
        let expected = Self.processes.indices.filter { index in
            let process = Self.processes[index]
            return !process.program.isKept(as: process.name)
                || index == damaged && Self.isCostly(change, for: process)
        }
        #expect(try await Self.cleared(fixture) == expected)
        #expect(try await fixture.store.clearPrograms() == nil, "nothing is left to find")
    }

    /// Of what kind an actor is, or that its path was cut, says nothing of where it is. One whose key is of a kind that
    /// this version does not know may be the app, and goes whole.
    @Test(arguments: ["key_truncated = 2", "kind = 99", "name_truncated = 2", "key_kind = 99"], [false, true])
    func `a damaged actor hides no browser`(change: String, isPrograms: Bool) async throws {
        let fixture = try await Self.stored([
            Process(.own, as: .app), Process(.planted, as: .app), Process(.planted, as: .itself),
        ])
        try await fixture.damage("UPDATE actor SET \(change) WHERE key_kind = \(isPrograms ? 2 : 1)")
        try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers)
        let costs = change == "key_kind = 99" ? [isPrograms ? 2 : 1] : []
        #expect(try await Self.cleared(fixture) == [0] + costs)
    }
}
