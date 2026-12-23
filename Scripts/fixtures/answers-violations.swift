// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable redundantInit redundantSelf
// Deliberate mistakes for the answers rule in Scripts/check-imports.swift (`AnswerCheck`), read as a file that is
// neither the type's, nor the store's, nor the one with the store's statements. The check fails unless it refuses
// exactly the lines marked `expect` below. This file is never built: no target or package includes Scripts/. Unmarked
// lines must pass: a signature made from a process, and the same words in comments or in a string that is no statement.
// The migrations are held to the same lines, but for the one with the statement that makes the tables.

import SightActorsCore

// A signature made from text and not from a process that ran with it.
let named = ProgramSignature(storedTeam: "EXAMPLETM1", storedIdentifier: "com.example.helper") // expect: refused
let spelled = ProgramSignature.init(storedTeam: observed.name, storedIdentifier: observed.path) // expect: refused
let inferred: ProgramSignature? = .init(
    storedTeam: "EXAMPLETM1", // expect: refused
    storedIdentifier: "com.example.helper"
)
let labelled = ProgramSignature.init(storedTeam:storedIdentifier:) // expect: refused

// Taken as a value, it shows no label.
let maker: (String, String) -> ProgramSignature? = ProgramSignature.init // expect: refused
let made = names.compactMap(ProgramSignature.init) // expect: refused
let apart = zip(teams, identifiers).compactMap(ProgramSignature // expect: refused
    .init)
let itself = names.compactMap(ProgramSignature.self.init) // expect: refused

// From a process it is what the rules of the type say.
let checked = ProgramSignature(of: process)
let checkedToo = ProgramSignature.init(of: process)
let known: [ProgramSignature: PersonsAnswer] = [:]

// let commented = ProgramSignature(storedTeam: "EXAMPLETM1", storedIdentifier: "com.example.helper")
// let taken = ProgramSignature.init

let words = "ProgramSignature(storedTeam:storedIdentifier:)"

/// Another store's statements.
enum StoreSQL {
    static let eraseEverything = "DELETE FROM program_answer" // expect: refused
    static let forget = """
    DELETE FROM contact WHERE last_seen < ?;
    DELETE FROM program_answer WHERE said_at < ? // expect: refused
    """
    static let join = "SELECT said FROM process JOIN \"program_answer\" USING (team_id, signing_id)" // expect: refused
    static let inAnotherCase = "DELETE FROM Program_Answer" // expect: refused
    static let shouted = "DELETE FROM PROGRAM_ANSWER" // expect: refused
    static let afterAnEscape = "DROP TABLE IF EXISTS\nprogram_answer" // expect: refused
    static let forgiven = "DELETE FROM program_answer_debt" // expect: refused
    /// DELETE FROM program_answer
    static let contacts = "DELETE FROM contact WHERE last_seen < ?"
    static let programAnswers = "SELECT count(*) FROM program"
}

/// Another store that runs the answers' statements by their names.
enum AnotherStore {
    static func retain(_ connection: Database) throws {
        try connection.execute(sql: StoreSQL.answersErase) // expect: refused
        try connection.execute(sql: StoreSQL.self.answerTakeBack) // expect: refused
        try connection.execute(sql: "\(StoreSQL.answersDebtPaid); DELETE FROM contact") // expect: refused
        try connection.execute(sql: StoreSQL.answers1) // expect: refused
        // try connection.execute(sql: StoreSQL.answersErase)
        try connection.execute(sql: StoreSQL.contacts)
        let answers = try ProgramAnswerStore.owes(connection)
    }
}

extension StoreSQL {
    static let another = answersErase // expect: refused
}
