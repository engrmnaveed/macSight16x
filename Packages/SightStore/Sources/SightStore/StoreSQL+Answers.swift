// SPDX-License-Identifier: Apache-2.0

/// The tables of the person's answers, and every statement that names one (store.md §16). No other file may name them,
/// and only `ProgramAnswerStore` may run what is here: `Scripts/check-imports.swift` holds both, so no erase,
/// retention or scrub of another's rows can reach an answer.
extension StoreSQL {
    /// Migration `answers-1`: what the person said each program is. Released migrations never change; a change is a
    /// new one.
    ///
    /// A program is its signature's team and identifier, each written as a registry file could write it, so neither
    /// can be a path or a name. `said` has the codes of an actor's kind: 0 just an app, 1 an agent, 2 a bot. `said_at`
    /// is Unix seconds by the Mac's clock, and `build` the version of Sight that wrote the row. `GLOB` reads a text up
    /// to its first NUL, so each CHECK refuses one of its own. Every CHECK is named, so a refusal names the rule.
    ///
    /// `program_answer_debt` has one row while the files may still hold a copy of an answer that is gone, and none
    /// otherwise.
    static let answers1 = """
    CREATE TABLE program_answer (
      team_id TEXT NOT NULL CONSTRAINT answer_team CHECK (length(CAST(team_id AS BLOB)) = 10
        AND team_id NOT GLOB '*[^A-Z0-9]*' AND instr(CAST(team_id AS BLOB), x'00') = 0),
      signing_id TEXT NOT NULL CONSTRAINT answer_identifier CHECK (length(CAST(signing_id AS BLOB)) BETWEEN 1 AND 256
        AND signing_id NOT GLOB '*[^A-Za-z0-9._-]*' AND instr(CAST(signing_id AS BLOB), x'00') = 0),
      said INTEGER NOT NULL CONSTRAINT answer_said CHECK (said IN (0, 1, 2)),
      said_at REAL NOT NULL,
      build TEXT NOT NULL CONSTRAINT answer_build CHECK (length(CAST(build AS BLOB)) BETWEEN 1 AND 32
        AND build NOT GLOB '*[^0-9.]*' AND instr(CAST(build AS BLOB), x'00') = 0),
      CONSTRAINT answer_key PRIMARY KEY (team_id, signing_id)
    ) STRICT, WITHOUT ROWID;
    CREATE TABLE program_answer_debt (
      id INTEGER PRIMARY KEY CONSTRAINT answer_debt_one CHECK (id = 1)
    ) STRICT;
    """

    /// Every answer.
    static let answersAll = "SELECT team_id, signing_id, said FROM program_answer"

    /// How many programs but this one have an answer, and how many of them are called an agent or a bot.
    static let answersOfOthers = """
    SELECT count(*) AS answers, count(*) FILTER (WHERE said IN (1, 2)) AS agents FROM program_answer
    WHERE NOT (team_id = :team_id AND signing_id = :signing_id)
    """

    /// One answer, in place of the one before it.
    static let answerKeep = """
    INSERT INTO program_answer (team_id, signing_id, said, said_at, build)
    VALUES (:team_id, :signing_id, :said, :said_at, :build)
    ON CONFLICT (team_id, signing_id) DO UPDATE SET said = excluded.said, said_at = excluded.said_at,
      build = excluded.build
    """

    static let answerTakeBack = "DELETE FROM program_answer WHERE team_id = :team_id AND signing_id = :signing_id"

    static let answersErase = "DELETE FROM program_answer"

    // MARK: - The debt

    /// Whether the files may still hold a copy of an answer that is gone, and the row that says so, put there and
    /// taken away.
    static let answersDebt = "SELECT EXISTS (SELECT 1 FROM program_answer_debt)"
    static let answersDebtOwed = "INSERT OR IGNORE INTO program_answer_debt (id) VALUES (1)"
    static let answersDebtPaid = "DELETE FROM program_answer_debt"

    /// Writes the answers' table again from its own rows, byte for byte. Emptying it overwrites every page it had
    /// (`secure_delete`), with whatever stood in their unused parts. The copy is in memory (`temp_store`).
    static let answersRewrite = """
    CREATE TEMP TABLE program_answer_copy AS SELECT * FROM program_answer;
    DELETE FROM program_answer;
    INSERT INTO program_answer SELECT * FROM temp.program_answer_copy ORDER BY team_id, signing_id;
    DROP TABLE temp.program_answer_copy;
    """
}
