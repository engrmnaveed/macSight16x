// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightSampling
import SightStore
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(5)))
struct RecordingOwnListTests {
    /// A helper signed by the browser's team, covered only when its app is listed at this place.
    private func previousRecord(_ rig: RecordingRig) async throws -> Int {
        let catalog = try BrowserCatalog(decoding: rig.catalog)
        let browser = try #require(catalog.entries.compactMap { $0.programs.first }.first { $0.team != nil })
        rig.reads.identity.withLock {
            $0 = SigningIdentity(
                signingIdentifier: ObservedString("example.reader"), teamIdentifier: browser.team,
                isPlatformBinary: false, isAdHoc: false, validity: .anchoredToApple
            )
        }
        let old = try await rig.running()
        try await rig.record(1, by: old, count: 1)
        try await rig.look(0, by: old)
        try await rig.advance {
            await old.glanceOpens()
            return try rig.count("SELECT count(*) FROM flow WHERE end_time IS NOT NULL") == 1
        }
        try await rig.look(0, by: old, after: 920)
        let store = try #require(await old.started.store)
        try await store.metrics.pull(from: old.parts.vitals)
        let now = try #require(old.parts.storeTime(of: store))
        await old.parts.runJobs(in: store, at: now)
        _ = await old.stop(.quit)
        rig.time.nextLook.withLock { $0 = .zero }
        let places = try rig.places()
        try #require(places.flows == 1 && places.contacts == 1 && places.destinations == 1 && places.minutes > 0)

        // The bundled file is number one. Give this temporary record a predecessor numbered zero.
        try rig.execute("""
        DROP TABLE own_browsers_used;
        CREATE TABLE own_browsers_used (id INTEGER PRIMARY KEY, sequence INTEGER NOT NULL) STRICT;
        INSERT INTO own_browsers_used VALUES (1, 0);
        """)
        rig.apps.answers.withLock { $0.readerListedUnder = browser.signingIdentifier }
        return catalog.sequence
    }

    private func startWithLaterList(
        _ rig: RecordingRig, _ owner: LiveWiring<RealParts>
    ) async throws -> Task<Void, Never> {
        let start = Task { await owner.start() }
        try await rig.wait { await owner.steps != nil }
        await owner.steps?.value
        let standing = await owner.standing
        if standing != .opening, standing != .recording {
            _ = await owner.stop(.quit)
        }
        try #require(standing == .opening || standing == .recording)
        return start
    }

    @Test(arguments: [false, true])
    func `a later bundled list clears before the first batch even if its number cannot be saved`(
        failNote: Bool
    ) async throws {
        let rig = try RecordingRig()
        let number = try await previousRecord(rig)
        // Opening the run comes before any batch can be written. Take the counts inside that write.
        try rig.execute("""
        CREATE TABLE at_open (places INTEGER, used INTEGER);
        CREATE TRIGGER observe_open BEFORE INSERT ON flow_run BEGIN
            INSERT INTO at_open SELECT
                (SELECT count(*) FROM flow WHERE remote_address IS NOT NULL OR local_address IS NOT NULL
                    OR host IS NOT NULL OR destination > 1 OR local_port IS NOT NULL OR remote_port IS NOT NULL)
                + (SELECT count(*) FROM destination WHERE id > 1)
                + (SELECT count(*) FROM contact)
                + (SELECT count(*) FROM flow_minute WHERE destination > 1),
                (SELECT sequence FROM own_browsers_used);
        END;
        """)
        if failNote {
            try rig.execute("""
            CREATE TRIGGER refuse BEFORE UPDATE ON own_browsers_used BEGIN SELECT RAISE(ABORT, 'no note'); END;
            """)
        }
        let owner = rig.make()
        let start = try await startWithLaterList(rig, owner)
        try await rig.finishStarting(owner, start)
        #expect(try rig.count("SELECT count(*) FROM at_open WHERE places = 0 AND used = 0") == 1)
        let store = try #require(await owner.started.store)
        #expect(try await store.persons.ownListUsed() == (failNote ? 0 : number))
        try await rig.record(2, by: owner, count: 2)
        #expect(try rig.places() == .none)
        if failNote {
            try rig.execute("DROP TRIGGER refuse")
            #expect(await owner.listsChanged())
            #expect(try await store.persons.ownListUsed() == number)
        }
        _ = await owner.stop(.quit)
    }

    @Test func `quitting after clearing leaves the earlier number and the next start clears again`() async throws {
        let rig = try RecordingRig()
        let number = try await previousRecord(rig)
        // Keep the run from opening so the quit lands between clearing and noting the number.
        try rig.execute("CREATE TRIGGER pause_open BEFORE INSERT ON flow_run BEGIN SELECT * FROM missing_table; END")
        let owner = rig.make()
        let start = try await startWithLaterList(rig, owner)
        try await rig.wait { rig.last?.consecutiveFailures == 1 }
        #expect(rig.last?.days == nil)
        #expect(try rig.count("SELECT count(*) FROM flow_run") == 1)
        #expect(try rig.places() == .none)
        #expect(try rig.count("SELECT sequence FROM own_browsers_used") == 0)
        _ = await owner.stop(.quit)
        rig.time.clock.pass(.seconds(1))
        await start.value
        #expect(try rig.count("SELECT sequence FROM own_browsers_used") == 0)
        // Put a place back in the closed fixture so a second clearing is observable.
        try rig.execute("""
        DROP TRIGGER pause_open;
        UPDATE flow SET remote_address = x'CB007101', remote_port = 443, remote_unknown = NULL,
            local_unknown = 1, host_unknown = 1, new_for_actor_unknown = 1, new_for_mac_unknown = 1,
            destination = NULL, destination_unknown = 1
        """)
        try #require(try rig.places().flows == 1)
        let again = try await rig.running()
        #expect(try rig.places() == .none)
        #expect(try rig.count("SELECT sequence FROM own_browsers_used") == number)
        _ = await again.stop(.quit)
    }
}
