// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
import SightFlows
@testable import SightStore
import Testing

/// What is kept of the apps that are on the list of browsers by the person's hand, for how long, and what a caller is
/// told when nothing was (store.md §19). Every app is made up.
struct PersonsBrowserStoreTests {
    private struct Fixture {
        let flows: FlowsDatabase
        let clock = ManualStoreClock(wall: Made.time(0))
        let store: PersonsBrowserStore

        init() async throws {
            flows = try await FlowsDatabase.make(withGraph: false)
            store = PersonsBrowserStore(database: flows.database, clock: clock)
        }
    }

    /// An app at a place, signed under an identifier or by nobody Sight can tell.
    private static func app(
        _ folder: String = "/Applications", _ name: String = "Example Web", _ identifier: String? = "com.example.web"
    ) throws -> BrowserApp {
        let place = "\(folder)/\(name).app"
        return try #require(BrowserApp(
            place: ObservedString(place),
            name: ObservedString(name),
            program: ObservedString("\(place)/Contents/MacOS/\(name)"),
            signing: identifier.map { identifier in
                SigningIdentity(
                    signingIdentifier: ObservedString(identifier),
                    teamIdentifier: ObservedString("EXAMPLETM1"),
                    isPlatformBinary: false,
                    isAdHoc: false,
                    validity: .anchoredToApple
                )
            }
        ))
    }

    private static func refusal(of call: () async throws -> Void) async -> PersonsBrowserRefusal? {
        do {
            try await call()
        } catch {
            return error as? PersonsBrowserRefusal
        }
        return nil
    }

    // MARK: - Keeping

    @Test func `a superseded reading can save neither a default nor a signature nor a sequence`() async throws {
        let fixture = try await Fixture()
        let row = try await fixture.store.keep(Self.app("/Applications", "Example Web", nil), as: .added)
        let stale = PersonsBrowserStore(database: fixture.flows.database, admitting: { false })
        let app = try Self.app()
        #expect(await Self.refusal { try await stale.noteOwnList(2) } == .notWritten)
        #expect(await Self.refusal { try await stale.keep(app, as: .defaultBrowser) } == .notWritten)
        #expect(await Self.refusal { try await stale.learn(app, for: row.id) } == .notWritten)
        #expect(await Self.refusal { try await stale.takeOff(row.id) } == .notWritten)
        #expect(try await fixture.store.browsers() == [row])
        #expect(try await fixture.store.ownListUsed() == nil)
    }

    @Test func `a new database has no app of the person's, and has used no list of Sight's own`() async throws {
        let fixture = try await Fixture()
        #expect(try await fixture.store.browsers() == [])
        #expect(try await fixture.store.ownListUsed() == nil)
    }

    @Test func `each app is read back as it was kept, also after Sight was opened again`() async throws {
        let fixture = try await Fixture()
        let first = try await fixture.store.keep(Self.app(), as: .added)
        fixture.clock.advance(by: 90.5)
        // A name is what an app calls itself, so it can be anything.
        let odd = try Self.app("/Applications", "x'; DROP TABLE persons_browser; \u{202E}\u{1F9ED}", nil)
        let second = try await fixture.store.keep(odd, as: .defaultBrowser)
        try await fixture.store.noteOwnList(3)
        #expect(first.app.signature == BrowserSignature(
            teamIdentifier: "EXAMPLETM1", signingIdentifier: "com.example.web", programName: "Example Web"
        ))
        #expect(second.app.signature == nil)
        #expect([first.since, second.since] == [Made.time(0), Made.time(90.5)])

        fixture.flows.database.close()
        let database = try await SightDatabase.open(at: fixture.flows.database.url)
        defer { database.close() }
        let reopened = PersonsBrowserStore(database: database)
        #expect(try await reopened.browsers() == [first, second])
        #expect(try await reopened.ownListUsed() == 3)
    }

    @Test func `an app that is there already stays there for the reason and since the time it has`() async throws {
        let fixture = try await Fixture()
        let added = try await fixture.store.keep(Self.app(), as: .added)
        fixture.clock.advance(by: 60)
        for ground in PersonsBrowser.Ground.allCases {
            #expect(try await fixture.store.keep(Self.app(), as: ground) == added)
        }
        #expect(try await fixture.store.browsers() == [added])
    }

    /// Were the first place dropped, where the copy there connects would be stored, and nobody would be told.
    @Test func `a copy of an app at another place is one more, and so is one that was moved`() async throws {
        let fixture = try await Fixture()
        let first = try await fixture.store.keep(Self.app(), as: .added)
        let second = try await fixture.store.keep(Self.app("/Volumes/Work"), as: .defaultBrowser)
        #expect(try await fixture.store.browsers() == [first, second])
    }

    @Test func `an app that calls itself something else now is the same app under its new name`() async throws {
        let fixture = try await Fixture()
        let before = try await fixture.store.keep(Self.app(), as: .defaultBrowser)
        let renamed = try #require(BrowserApp(
            storedPlace: before.app.place.untrusted,
            name: ObservedString("Example Web 2"),
            signature: before.app.signature
        ))
        let after = try await fixture.store.keep(renamed, as: .added)
        #expect(after == PersonsBrowser(id: before.id, app: renamed, ground: .defaultBrowser, since: before.since))
        #expect(try await fixture.store.browsers() == [after])
    }

    @Test func `a signature that is read later is learned, and one that cannot be read is not lost`() async throws {
        let fixture = try await Fixture()
        let unsigned = try await fixture.store.keep(Self.app("/Applications", "Example Web", nil), as: .added)
        let signed = try await fixture.store.keep(Self.app(), as: .added)
        #expect(signed.id == unsigned.id && signed.app.signature != nil)
        #expect(try await fixture.store.keep(Self.app("/Applications", "Example Web", nil), as: .added) == signed)
        #expect(try await fixture.store.browsers() == [signed])
    }

    /// Whoever makes a list has read the apps some time before, and the person can have taken one off since.
    @Test func `an app learns who signs it by its number, and none is put on the list for that`() async throws {
        let fixture = try await Fixture()
        let unsigned = try await fixture.store.keep(Self.app("/Applications", "Example Web", nil), as: .defaultBrowser)
        let other = try await fixture.store.keep(Self.app("/Applications", "Other", nil), as: .added)
        for (app, id) in try [
            (Self.app("/Applications", "Example Web", nil), unsigned.id), (Self.app(), other.id),
            (Self.app("/Volumes/Work"), unsigned.id), (Self.app(), PersonsBrowser.ID(rawValue: 99)),
        ] {
            #expect(try await fixture.store.learn(app, for: id) == nil)
        }
        #expect(try await fixture.store.browsers() == [unsigned, other])

        let learned = try await fixture.store.learn(Self.app(), for: unsigned.id)
        #expect(try learned == PersonsBrowser(
            id: unsigned.id, app: Self.app(), ground: .defaultBrowser, since: unsigned.since
        ))
        #expect(try await fixture.store.browsers() == [learned, other])
        #expect(try await fixture.store.learn(Self.app(), for: unsigned.id) == nil, "it knows")
        let another = try Self.app("/Applications", "Example Web", "com.example.b")
        #expect(try await fixture.store.learn(another, for: unsigned.id) == nil, "it is another app")

        try await fixture.store.takeOff(other.id)
        #expect(try await fixture.store.learn(Self.app("/Applications", "Other"), for: other.id) == nil)
        #expect(try await fixture.store.browsers() == [learned])
    }

    /// Only an older version could have left one without a signature beside it. Which of the two the app is that is
    /// there now, its signature says.
    @Test func `an app that is kept at a place under its signature teaches no other there`() async throws {
        let fixture = try await Fixture()
        let signed = try await fixture.store.keep(Self.app(), as: .added)
        try await fixture.flows.pool.write { connection in
            try connection.execute(
                sql: "INSERT INTO persons_browser (place, name, ground, since) VALUES (?, 'x', 0, 0)",
                arguments: [signed.app.place.untrusted]
            )
        }
        let unsigned = try #require(await fixture.store.browsers().last)
        #expect(try await fixture.store.learn(Self.app(), for: unsigned.id) == nil)
        #expect(try await fixture.store.browsers() == [signed, unsigned])
    }

    /// Another app in the place of one that has a signature is another app. Both stay: in doubt less is kept.
    @Test func `another app at the same place is one more`() async throws {
        let fixture = try await Fixture()
        let first = try await fixture.store.keep(Self.app(), as: .added)
        let second = try await fixture.store.keep(Self.app("/Applications", "Example Web", "com.example.b"), as: .added)
        #expect(try await fixture.store.browsers() == [first, second])
    }

    /// Two ways to write one letter are two folders to a list of browsers, which goes by bytes.
    @Test func `a place is kept by its bytes`() async throws {
        let fixture = try await Fixture()
        try await fixture.store.keep(Self.app("/Applications", "Caf\u{E9}"), as: .added)
        try await fixture.store.keep(Self.app("/Applications", "Cafe\u{301}"), as: .added)
        let places = try await fixture.store.browsers().map { Array($0.app.place.untrusted.utf8) }
        #expect(places == ["Caf\u{E9}", "Cafe\u{301}"].map { Array("/Applications/\($0).app".utf8) })
    }

    @Test func `one app over the limit is refused, and a default browser is not`() async throws {
        let fixture = try await Fixture()
        try await fixture.flows.pool.write { connection in
            for number in 0 ..< PersonsBrowserStore.addedLimit {
                try connection.execute(
                    sql: "INSERT INTO persons_browser (place, name, ground, since) VALUES (?, 'x', 0, 0)",
                    arguments: ["/Applications/Example \(number).app"]
                )
            }
        }
        #expect(await Self.refusal { try await fixture.store.keep(Self.app(), as: .added) } == .tooMany)
        #expect(try await fixture.store.browsers().count == PersonsBrowserStore.addedLimit)
        try await fixture.store.keep(Self.app(), as: .defaultBrowser)
        #expect(try await fixture.store.browsers().count == PersonsBrowserStore.addedLimit + 1)
    }

    // MARK: - Taking off

    @Test func `an app that is taken off is gone, and the files are then to be rebuilt without it`() async throws {
        let fixture = try await Fixture()
        let first = try await fixture.store.keep(Self.app(), as: .added)
        let second = try await fixture.store.keep(Self.app("/Applications", "Other", "com.example.b"), as: .added)
        let mark = { try await fixture.flows.pool.read(SightDatabase.owedCompaction) }
        try await fixture.store.takeOff(PersonsBrowser.ID(rawValue: second.id.rawValue + 1))
        #expect(try await mark() == nil, "nothing was there to take off")

        try await fixture.store.takeOff(first.id)
        #expect(try await fixture.store.browsers() == [second])
        #expect(try await mark() == .cleared)
        #expect(fixture.flows.database.debt.withLock(\.reason) == .cleared)
    }

    /// Whoever was slow, or asked twice, still holds the number of an app that is gone. The next app must not have it.
    @Test func `taking an app off twice takes off no other that came in between`() async throws {
        let fixture = try await Fixture()
        let first = try await fixture.store.keep(Self.app(), as: .added)
        try await fixture.store.takeOff(first.id)
        let next = try await fixture.store.keep(Self.app("/Applications", "Next", "com.example.b"), as: .defaultBrowser)
        try await fixture.store.takeOff(first.id)
        #expect(try await fixture.store.browsers() == [next])
        #expect(next.id != first.id)

        // Nor after Sight was opened again, with nothing left in the table to count from.
        try await fixture.store.takeOff(next.id)
        fixture.flows.database.close()
        let database = try await SightDatabase.open(at: fixture.flows.database.url)
        defer { database.close() }
        let last = try await PersonsBrowserStore(database: database).keep(Self.app(), as: .added)
        #expect(![first.id, next.id].contains(last.id))
    }
}

// MARK: - What it is told, and what it tells

extension PersonsBrowserStoreTests {
    @Test func `text in place of the list number refuses the read`() async throws {
        let fixture = try await Fixture()
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: """
            DROP TABLE own_browsers_used;
            CREATE TABLE own_browsers_used (id INTEGER PRIMARY KEY, sequence TEXT);
            INSERT INTO own_browsers_used VALUES (1, 'unknown');
            """)
        }
        #expect(await Self.refusal { _ = try await fixture.store.ownListUsed() } == .notRead)
    }

    /// No stored value can change the type of count(*). Give the writer a count that returns text.
    @Test func `text in place of the count refuses the addition`() async throws {
        let fixture = try await Fixture()
        let first = try await fixture.store.keep(Self.app(), as: .added)
        let count = try await fixture.flows.pool.write { connection in
            connection.add(function: DatabaseFunction("count", argumentCount: 0) { _ in "many" })
            return try String.fetchOne(connection, sql: StoreSQL.personsBrowsersAdded)
        }
        #expect(count == "many")
        #expect(await Self.refusal {
            try await fixture.store.keep(Self.app("/Applications", "Other"), as: .added)
        } == .notWritten)
        #expect(try await fixture.store.browsers() == [first])
    }

    @Test func `the number of the own list is the last one noted`() async throws {
        let fixture = try await Fixture()
        for sequence in [1, 4, 2] {
            try await fixture.store.noteOwnList(sequence)
            #expect(try await fixture.store.ownListUsed() == sequence)
        }
        #expect(await Self.refusal { try await fixture.store.noteOwnList(0) } == .notWritten)
    }

    /// A list that lacked an app, with nothing said, would have Sight store where that app connects.
    @Test func `a row that cannot be read fails the whole`() async throws {
        let fixture = try await Fixture()
        try await fixture.store.keep(Self.app(), as: .added)
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: """
            PRAGMA ignore_check_constraints = ON;
            INSERT INTO persons_browser (place, name, ground, since) VALUES ('nowhere', 'x', 0, 0);
            PRAGMA ignore_check_constraints = OFF
            """)
        }
        #expect(await Self.refusal { _ = try await fixture.store.browsers() } == .notRead)
    }

    @Test func `a closed database says so to every call`() async throws {
        let fixture = try await Fixture()
        fixture.flows.database.close()
        let store = fixture.store
        #expect(await Self.refusal { _ = try await store.browsers() } == .notOpen)
        #expect(await Self.refusal { _ = try await store.ownListUsed() } == .notOpen)
        #expect(await Self.refusal { try await store.keep(Self.app(), as: .added) } == .notOpen)
        #expect(await Self.refusal {
            try await store.learn(Self.app(), for: PersonsBrowser.ID(rawValue: 1))
        } == .notOpen)
        #expect(await Self.refusal { try await store.takeOff(PersonsBrowser.ID(rawValue: 1)) } == .notOpen)
        #expect(await Self.refusal { try await store.noteOwnList(1) } == .notOpen)
    }
}
