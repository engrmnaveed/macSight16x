// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows

/// Keeps which apps are on the list of browsers by the person's hand: those they added, and those Sight saw as their
/// default browser, which stay once another is (`../decisions.md` #185, #196).
///
/// It is the only reader and writer of its tables. "Delete everything" leaves them, or Sight would store at once where
/// those apps connect. Taking an app off the list is the person's own act and the one thing that deletes a row. What
/// is on the list and what is cleared for it is not this store's: it says what was saved. How it works is in
/// docs/engineering/store.md §19.
public struct PersonsBrowserStore: PersonsBrowserKeeper {
    private static let log = SightLog(.store)

    /// The most apps a person may add. One that was the default browser is always kept.
    public static let addedLimit = 256

    /// The database the store writes to.
    public let database: SightDatabase

    private let clock: any StoreClock
    private let admitting: @Sendable () -> Bool

    /// Makes a store over an open database.
    public init(
        database: SightDatabase, clock: any StoreClock = SystemStoreClock(),
        admitting: @escaping @Sendable () -> Bool = { true }
    ) {
        self.database = database
        self.clock = clock
        self.admitting = admitting
    }

    // MARK: - Reading

    /// Every app, in the order they came to the list.
    ///
    /// A row that cannot be read fails the whole: with an app left out in silence, where it connects would be stored.
    public func browsers() async throws(PersonsBrowserRefusal) -> [PersonsBrowser] {
        try await read("read the person's browsers") { connection in
            try FlowRow.fetchAll(connection.makeStatement(sql: StoreSQL.personsBrowsers), [:]).map(Self.browser)
        }
    }

    /// The number of the last list of Sight's own that was used, or `nil` before the first.
    public func ownListUsed() async throws(PersonsBrowserRefusal) -> Int? {
        try await read("read the number of the own list") { connection in
            let statement = try connection.makeStatement(sql: StoreSQL.ownBrowsersUsed)
            return try FlowRow.fetchOne(statement, [:])?.value("sequence")
        }
    }

    // MARK: - Writing

    /// Keeps an app on the list, and gives it as it is kept.
    ///
    /// An app is known by its place and its signature together, so a copy elsewhere is one more, and so is an app that
    /// was moved: no place is dropped here, or where that copy connects would be stored. An app that is there already
    /// stays there for the reason it has, since when it has it, and takes on what it is called now. A signature that
    /// is read later is learned, and an app whose signature could not be read this time stays as it was.
    @discardableResult
    public func keep(
        _ app: BrowserApp,
        as ground: PersonsBrowser.Ground
    ) async throws(PersonsBrowserRefusal) -> PersonsBrowser {
        let time = clock.now().wall
        return try await write("keep a browser") { connection in
            if let known = try Self.known(app, in: connection) {
                guard app.signature != nil || known.app.signature == nil, known.app != app else { return known }
                return try Self.update(known, to: app, in: connection)
            }
            if ground == .added {
                let statement = try connection.makeStatement(sql: StoreSQL.personsBrowsersAdded)
                guard let row = try FlowRow.fetchOne(statement, [:]) else { throw FlowRowRefusal.missing }
                let added: Int = try row.value("added")
                guard added < Self.addedLimit else { throw PersonsBrowserRefusal.tooMany }
            }
            let columns = app.columns + ["ground": ground.code, "since": time.stored]
            try connection.execute(sql: StoreSQL.personsBrowserKeep, arguments: columns.arguments)
            let id = PersonsBrowser.ID(rawValue: connection.lastInsertedRowID)
            return PersonsBrowser(id: id, app: app, ground: ground, since: time)
        }
    }

    /// Teaches an app that is kept without a signature who signs it, from the app that is at its place now, and gives
    /// it as it is kept from then on, or `nil` where it taught nothing.
    ///
    /// The number says which app is meant. Making a list takes a while, and one that the person took off meanwhile
    /// must not come back, as it would by `keep(_:as:)`. Nothing is learned from an app at another place, from one
    /// with no checked signature, or from one that is kept at that place itself: the one without a signature is
    /// another then. The name it is kept with stays: of an app that is looked up at its place, what it calls itself is
    /// not read (`InstalledApps.currentApp(at:)`).
    @discardableResult
    public func learn(
        _ app: BrowserApp,
        for id: PersonsBrowser.ID
    ) async throws(PersonsBrowserRefusal) -> PersonsBrowser? {
        try await write("learn who signs a browser") { connection in
            guard app.signature != nil, let known = try Self.known(app, in: connection), known.id == id,
                  known.app.signature == nil,
                  let taught = BrowserApp(
                      storedPlace: known.app.place.untrusted, name: known.app.name, signature: app.signature
                  )
            else { return nil }
            return try Self.update(known, to: taught, in: connection)
        }
    }

    /// Takes an app off the list. One that is gone by then is no fault. Whether it may be, as the default browser may
    /// not, is the caller's to know.
    ///
    /// The files are then owed a rebuild without it, as after anything a person takes back (store.md §15.8).
    public func takeOff(_ id: PersonsBrowser.ID) async throws(PersonsBrowserRefusal) {
        let wasThere = try await write("take a browser off") { [database] connection in
            try connection.execute(sql: StoreSQL.personsBrowserTakeOff, arguments: ["id": id.rawValue])
            guard connection.changesCount > 0 else { return false }
            try SightDatabase.oweCompaction(connection, for: .cleared)
            database.debt.withLock { $0.owe(.cleared) }
            return true
        }
        if wasThere {
            await database.emptyLog()
        }
    }

    /// Notes the number of the list of Sight's own that is in use from now on.
    public func noteOwnList(_ sequence: Int) async throws(PersonsBrowserRefusal) {
        try await write("note the number of the own list") { connection in
            try connection.execute(sql: StoreSQL.ownBrowsersNote, arguments: ["sequence": sequence])
        }
    }

    // MARK: - Rows

    /// The app that this one is, or `nil`: of those at its place the one with its signature, or else the one with none.
    /// One that has no signature now is the first there.
    private static func known(_ app: BrowserApp, in connection: Database) throws -> PersonsBrowser? {
        let statement = try connection.makeStatement(sql: StoreSQL.personsBrowsersAt)
        let there = try FlowRow.fetchAll(statement, ["place": app.place.untrusted]).map(browser)
        guard let signature = app.signature else { return there.first }
        let signed = there.first { one in
            one.app.signature?.teamIdentifier == signature.teamIdentifier
                && one.app.signature?.signingIdentifier == signature.signingIdentifier
        }
        return signed ?? there.first { $0.app.signature == nil }
    }

    /// Writes what an app that is kept is like now, and gives it as it is then kept.
    private static func update(
        _ known: PersonsBrowser,
        to app: BrowserApp,
        in connection: Database
    ) throws -> PersonsBrowser {
        let columns = app.columns + ["id": known.id.rawValue]
        try connection.execute(sql: StoreSQL.personsBrowserUpdate, arguments: columns.arguments)
        return PersonsBrowser(id: known.id, app: app, ground: known.ground, since: known.since)
    }

    private static func browser(_ row: FlowRow) throws -> PersonsBrowser {
        let team: String? = try row.optional("team_id")
        let signature = try team.map { team in
            try BrowserSignature(
                teamIdentifier: team,
                signingIdentifier: row.value("signing_id"),
                programName: row.value("program") as String
            )
        }
        let app = try BrowserApp(
            storedPlace: row.value("place"), name: ObservedString(row.value("name")), signature: signature
        )
        guard let app else { throw FlowRowRefusal.malformed }
        let id = try PersonsBrowser.ID(rawValue: row.value("id"))
        return try PersonsBrowser(id: id, app: app, ground: row.coded("ground"), since: row.time("since"))
    }

    // MARK: - Transactions

    private func read<Value: Sendable>(
        _ job: StaticString,
        _ work: @escaping @Sendable (Database) throws -> Value
    ) async throws(PersonsBrowserRefusal) -> Value {
        guard !database.isClosed else { throw .notOpen }
        do {
            return try await database.pool.read(work)
        } catch {
            Self.logFailure(job, error)
            throw .notRead
        }
    }

    /// Runs one write transaction, or says why it kept nothing.
    private func write<Value: Sendable>(
        _ job: StaticString,
        _ work: @escaping @Sendable (Database) throws -> Value
    ) async throws(PersonsBrowserRefusal) -> Value {
        guard !database.isClosed else { throw .notOpen }
        do {
            return try await database.pool.write { [admitting] connection in
                // A list may have been superseded while waiting behind another writer.
                guard admitting() else { throw PersonsBrowserRefusal.notWritten }
                return try work(connection)
            }
        } catch let refusal as PersonsBrowserRefusal {
            throw refusal
        } catch {
            Self.logFailure(job, error)
            throw .notWritten
        }
    }

    /// The log has SQLite's number, never a message, which can carry values.
    private static func logFailure(_ job: StaticString, _ error: any Error) {
        log.error("Could not \(job, privacy: .public) (code \(SightDatabase.resultCode(error), privacy: .public))")
    }
}

private extension BrowserApp {
    /// The columns of what the app is like.
    var columns: FlowColumns {
        [
            "place": place.untrusted, "team_id": signature?.teamIdentifier,
            "signing_id": signature?.signingIdentifier, "program": signature?.programName, "name": name.untrusted,
        ]
    }
}
