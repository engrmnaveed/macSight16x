// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightActorsSessions
import SightCore
import SightFlows

/// Keeps what the person said programs are, until they take it back or delete everything (actors-and-agents.md §5).
///
/// It is the only reader and writer of its tables. A program is known by its checked signature and by nothing else:
/// every call takes a `ProgramSignature`, which nobody can make from a path or a name, and the table refuses one too.
/// An answer is a setting and no activity, so nothing the store does with age or size deletes one. How it works is in
/// docs/engineering/store.md §16.
public struct ProgramAnswerStore: PersonsAnswers {
    static let log = SightLog(.store)

    /// The database the store writes to.
    public let database: SightDatabase

    /// The version of Sight that writes, as each row says.
    private let build: String

    private let clock: any StoreClock

    /// Empties the database's log into its file.
    private let emptyLog: EmptyLog

    /// Makes a store over an open database, for a build of Sight by its number, or `nil` if that is not 1 to 32 digits
    /// and points, as the table takes it.
    public init?(database: SightDatabase, build: String, clock: any StoreClock = SystemStoreClock()) {
        self.init(database: database, build: build, clock: clock, emptyLog: SightDatabase.truncateWAL)
    }

    /// Makes a store that empties the log as the caller says.
    init?(
        database: SightDatabase,
        build: String,
        clock: any StoreClock,
        emptyLog: @escaping EmptyLog
    ) {
        let digits = UInt8(ascii: "0") ... UInt8(ascii: "9")
        guard (1 ... 32).contains(build.utf8.count),
              build.utf8.allSatisfy({ digits.contains($0) || $0 == UInt8(ascii: ".") })
        else { return nil }
        self.database = database
        self.build = build
        self.clock = clock
        self.emptyLog = emptyLog
    }

    // MARK: - Reading

    /// Everything the person said, by program. A row that holds what no answer can is not used, and stays.
    public func answers() async throws(AnswerRefusal) -> [ProgramSignature: PersonsAnswer] {
        guard !database.isClosed else { throw .notOpen }
        let rows: [(program: ProgramSignature, said: PersonsAnswer)?]
        do {
            rows = try await database.pool.read { connection in
                try FlowRow.fetchAll(connection.makeStatement(sql: StoreSQL.answersAll), [:]).map(Self.answer)
            }
        } catch {
            Self.log.error("Could not read the answers (code \(SightDatabase.resultCode(error), privacy: .public))")
            throw .notRead
        }
        let used = rows.compactMap(\.self)
        if used.count < rows.count {
            Self.log.error("Left out \(rows.count - used.count, privacy: .public) answers that hold what none can")
        }
        return Dictionary(used.map { ($0.program, $0.said) }, uniquingKeysWith: { first, _ in first })
    }

    /// The answer in a row, made again by the types' own rules, or `nil` where they refuse it.
    private static func answer(_ row: FlowRow) -> (program: ProgramSignature, said: PersonsAnswer)? {
        guard let team: String = try? row.value("team_id"),
              let identifier: String = try? row.value("signing_id"),
              let code: Int64 = try? row.value("said"),
              let program = ProgramSignature(storedTeam: team, storedIdentifier: identifier),
              let said = PersonsAnswer(storedCode: code)
        else { return nil }
        return (program, said)
    }

    // MARK: - Writing

    /// Keeps what the person said a program is, in place of what they said before. One over a limit is refused
    /// (`AnswerLimits`), and nothing changes. Any other error too means that nothing did; a copy of the earlier answer
    /// that could not be cleaned out of the files yet is none, and stays owed.
    public func keep(_ answer: PersonsAnswer, for program: ProgramSignature) async throws(AnswerRefusal) {
        let time = clock.now().wall
        try await write("keep an answer") { [build] connection in
            let key = Self.key(program)
            // Counted in the transaction that writes, so that two answers cannot both take the last place.
            let others = try FlowRow.fetchOne(connection.makeStatement(sql: StoreSQL.answersOfOthers), key)
            let (answers, agents): (Int, Int) = try (others?.value("answers") ?? 0, others?.value("agents") ?? 0)
            guard answers < AnswerLimits.answers else { throw AnswerRefusal.tooManyAnswers }
            guard answer == .app || agents < AnswerLimits.agentsAndBots else {
                throw AnswerRefusal.tooManyAgentsAndBots
            }
            // The answer before it is taken back, and owes what every one that is gone does.
            try connection.execute(sql: StoreSQL.answerTakeBack, arguments: key.arguments)
            try Self.oweForWhatIsGone(connection)
            let row: FlowColumns = ["said": answer.storedCode, "said_at": time.stored, "build": build]
            try connection.execute(sql: StoreSQL.answerKeep, arguments: (key + row).arguments)
        }
    }

    /// Forgets what the person said a program is, if they said anything.
    ///
    /// It throws only when the answer stands as it was. A copy that could not be cleaned out of the files yet is no
    /// error to the caller, and stays owed (`ProgramAnswerStore+Debt.swift`).
    public func takeBack(_ program: ProgramSignature) async throws(AnswerRefusal) {
        try await write("take back an answer") { connection in
            try connection.execute(sql: StoreSQL.answerTakeBack, arguments: Self.key(program).arguments)
            try Self.oweForWhatIsGone(connection)
        }
    }

    /// Forgets everything the person said.
    ///
    /// It throws only when nothing was erased. The result says whether the files may still hold a copy: after `failed`
    /// they may, though the table is empty. The live owner retries the clean-up each minute. The next write of an
    /// answer (including this call again) and the next opening also try while it is owed. `notOwed` means there was
    /// nothing to erase.
    @discardableResult
    public func eraseAll() async throws(AnswerRefusal) -> FlowCompaction {
        try await write("erase the answers", Self.erase)
    }

    static func debt(in pool: DatabasePool) async -> Bool {
        await (try? pool.read(owes)) ?? true
    }

    static func erase(_ connection: Database) throws {
        try connection.execute(sql: StoreSQL.answersErase)
        try oweForWhatIsGone(connection)
    }

    /// Runs one write transaction, says why it kept nothing if it did not, and then pays what is owed, from this
    /// write or from an earlier one. The log has SQLite's number, never a message, which can carry values.
    @discardableResult
    private func write(
        _ job: StaticString,
        _ work: @escaping @Sendable (Database) throws -> Void
    ) async throws(AnswerRefusal) -> FlowCompaction {
        guard !database.isClosed else { throw .notOpen }
        let owes: Bool
        do {
            owes = try await database.pool.write { connection in
                try work(connection)
                return try Self.owes(connection)
            }
        } catch let refusal as AnswerRefusal {
            throw refusal
        } catch {
            let code = SightDatabase.resultCode(error)
            Self.log.error("Could not \(job, privacy: .public) (code \(code, privacy: .public))")
            throw .notWritten
        }
        return owes ? await Self.payDebt(of: database.pool, by: emptyLog) : .notOwed
    }

    /// A program's key, as bound arguments. The rules of its type let no other text in.
    private static func key(_ program: ProgramSignature) -> FlowColumns {
        ["team_id": program.team.untrusted, "signing_id": program.signingIdentifier.untrusted]
    }
}

extension PersonsAnswer {
    /// The answer as the table keeps it: the code of the kind of actor it makes (`ActorKind`).
    var storedCode: Int64 {
        switch self {
        case .app: ActorKind.app.code
        case .agent: ActorKind.agent.code
        case .bot: ActorKind.bot.code
        }
    }

    /// The answer with a stored code, or `nil` if none has it.
    init?(storedCode code: Int64) {
        guard let answer = Self.allCases.first(where: { $0.storedCode == code }) else { return nil }
        self = answer
    }
}
