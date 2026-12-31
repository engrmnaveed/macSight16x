// SPDX-License-Identifier: Apache-2.0

@testable import SightStore

extension StoreSQL {
    /// The definitions Sight wrote. SQLite's implicit indexes have no text.
    static let sightDefinitions = """
    SELECT type || ' ' || name, CAST(sql AS BLOB) FROM main.sqlite_schema
    WHERE sql IS NOT NULL AND name NOT IN ('sqlite_sequence', 'grdb_migrations')
    """

    static let alteredDefinitions = """
    SELECT sql FROM main.sqlite_schema WHERE type = 'table' AND name IN ('session', 'process', 'metric_gap')
    ORDER BY name
    """

    /// Put the last two additions back with different quoting and spacing. Give the rebuilt table its final name
    /// directly. These are the rules of flows-3 and metrics-2, including every CHECK.
    static let otherSpelling = """
    ALTER TABLE process DROP COLUMN signing_none;
    ALTER TABLE process ADD COLUMN "signing_none"
      INTEGER   NOT NULL DEFAULT 0
      CONSTRAINT signing_none_flag CHECK (signing_none IN (0, 1))
      CONSTRAINT signing_none_without_id CHECK (signing_none = 0 OR (signing_id IS NULL AND signing_unknown IS 2));
    ALTER TABLE session DROP COLUMN root_signing_none;
    ALTER TABLE session ADD COLUMN [root_signing_none]   INTEGER NOT NULL DEFAULT 0
      CONSTRAINT root_signing_none_flag CHECK (root_signing_none IN (0, 1))
      CONSTRAINT root_signing_none_without_id
        CHECK (root_signing_none = 0 OR (root_signing_id IS NULL AND root_signing_unknown IS 2));
    DROP TABLE metric_gap;
    CREATE TABLE metric_gap (
      "source" TEXT NOT NULL, start REAL NOT NULL,
      finish REAL NOT NULL CHECK (finish >= start),
      reason TEXT NOT NULL CHECK (typeof(reason) = 'text'),
      PRIMARY KEY (source, start, reason)
    ) WITHOUT ROWID;
    """

    static let extraIndex = "CREATE INDEX other ON process (pid)"
    static let extraView = "CREATE VIEW other AS SELECT * FROM process"
    static let extraGeneratedColumn = "ALTER TABLE process ADD COLUMN copy TEXT AS (path) VIRTUAL"
    static let statistics = "ANALYZE"
    static let otherIndexColumn = """
    DROP INDEX flow_first_seen;
    CREATE INDEX flow_first_seen ON flow (actor);
    """
    static let reorderedIndex = """
    DROP INDEX flow_actor_first_seen;
    CREATE INDEX flow_actor_first_seen ON flow (first_seen, actor);
    """
    static let otherPredicate = """
    DROP INDEX flow_process;
    CREATE INDEX flow_process ON flow (process) WHERE process IS NULL;
    """

    /// The same columns and keys as process. Both leave out the CHECKs that the erase cannot see on this table.
    /// Of what it checks, only the reference to session is missing here.
    static let missingSessionReference = """
    DROP TABLE process;
    CREATE TABLE process (
      id INTEGER PRIMARY KEY, pid INTEGER NOT NULL, start INTEGER NOT NULL,
      path TEXT, path_truncated INTEGER NOT NULL DEFAULT 0, path_unknown INTEGER,
      name TEXT, name_truncated INTEGER NOT NULL DEFAULT 0, name_unknown INTEGER,
      signing_id TEXT, signing_id_truncated INTEGER NOT NULL DEFAULT 0,
      team_id TEXT, team_id_truncated INTEGER NOT NULL DEFAULT 0,
      platform INTEGER, ad_hoc INTEGER, validity INTEGER, signing_unknown INTEGER,
      parent_pid INTEGER, parent_start INTEGER, parent_unknown INTEGER, account INTEGER, account_unknown INTEGER,
      actor INTEGER NOT NULL REFERENCES actor (id), session INTEGER,
      first_seen REAL NOT NULL, exit_time REAL, exit_exact INTEGER, signing_none INTEGER NOT NULL DEFAULT 0,
      UNIQUE (pid, start)
    ) STRICT;
    """

    /// Both references are here, but the table is no longer STRICT.
    static let processWithoutStrict = """
    DROP TABLE process;
    CREATE TABLE process (
      id INTEGER PRIMARY KEY, pid INTEGER NOT NULL, start INTEGER NOT NULL,
      path TEXT, path_truncated INTEGER NOT NULL DEFAULT 0, path_unknown INTEGER,
      name TEXT, name_truncated INTEGER NOT NULL DEFAULT 0, name_unknown INTEGER,
      signing_id TEXT, signing_id_truncated INTEGER NOT NULL DEFAULT 0,
      team_id TEXT, team_id_truncated INTEGER NOT NULL DEFAULT 0,
      platform INTEGER, ad_hoc INTEGER, validity INTEGER, signing_unknown INTEGER,
      parent_pid INTEGER, parent_start INTEGER, parent_unknown INTEGER, account INTEGER, account_unknown INTEGER,
      actor INTEGER NOT NULL REFERENCES actor (id), session INTEGER REFERENCES session (id),
      first_seen REAL NOT NULL, exit_time REAL, exit_exact INTEGER, signing_none INTEGER NOT NULL DEFAULT 0,
      UNIQUE (pid, start)
    );
    """

    /// Each differs from metrics-2 in just one respect. The samples fit all five definitions.
    static let otherType = """
    DROP TABLE metric_gap;
    CREATE TABLE metric_gap (
      source TEXT NOT NULL, start REAL NOT NULL, finish NUMERIC NOT NULL CHECK (finish >= start),
      reason TEXT NOT NULL CHECK (typeof(reason) = 'text'), PRIMARY KEY (source, start, reason)
    ) WITHOUT ROWID;
    """
    static let nullableFinish = """
    DROP TABLE metric_gap;
    CREATE TABLE metric_gap (
      source TEXT NOT NULL, start REAL NOT NULL, finish REAL CHECK (finish >= start),
      reason TEXT NOT NULL CHECK (typeof(reason) = 'text'), PRIMARY KEY (source, start, reason)
    ) WITHOUT ROWID;
    """
    static let otherDefault = """
    DROP TABLE metric_gap;
    CREATE TABLE metric_gap (
      source TEXT NOT NULL, start REAL NOT NULL, finish REAL NOT NULL DEFAULT 0 CHECK (finish >= start),
      reason TEXT NOT NULL CHECK (typeof(reason) = 'text'), PRIMARY KEY (source, start, reason)
    ) WITHOUT ROWID;
    """
    static let otherKey = """
    DROP TABLE metric_gap;
    CREATE TABLE metric_gap (
      source TEXT NOT NULL, start REAL NOT NULL, finish REAL NOT NULL CHECK (finish >= start),
      reason TEXT NOT NULL CHECK (typeof(reason) = 'text'), PRIMARY KEY (source, reason, start)
    ) WITHOUT ROWID;
    """

    /// Same table and column information. Only index_xinfo reveals the changed direction.
    static let descendingKey = """
    DROP TABLE metric_gap;
    CREATE TABLE metric_gap (
      source TEXT NOT NULL, start REAL NOT NULL, finish REAL NOT NULL CHECK (finish >= start),
      reason TEXT NOT NULL CHECK (typeof(reason) = 'text'), PRIMARY KEY (source, start, reason DESC)
    ) WITHOUT ROWID;
    """
}
