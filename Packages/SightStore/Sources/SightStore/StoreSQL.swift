// SPDX-License-Identifier: Apache-2.0

/// Every SQL statement the store runs, as fixed text with `?` placeholders.
///
/// Values only ever travel as bound arguments. Nothing is interpolated or concatenated into these strings, and no
/// other file in the package holds SQL: `Scripts/check-sql.swift` checks both (hard rule 4).
enum StoreSQL {
    // MARK: - Connection

    /// Set on every connection (store.md §8):
    /// - each commit is synced with fsync, which on macOS reaches the drive but may wait in its cache, so a commit
    ///   survives the app crashing; `fullfsync` stays off for commits;
    /// - each checkpoint flushes the drive's cache too (`checkpoint_fullfsync`), so what is copied into the database
    ///   file survives a power loss;
    /// - the WAL is cut back to 8 MiB after a checkpoint;
    /// - sorts happen in memory rather than in a temporary file (about 12% fewer bytes written by a seal);
    /// - what is deleted is overwritten with zeros, on pages that become free too, which the system's own setting
    ///   leaves as they were (§15.8). The clean-up after an answer that is gone depends on it (§16).
    static let connectionPragmas = """
    PRAGMA synchronous = FULL; PRAGMA fullfsync = OFF; PRAGMA checkpoint_fullfsync = ON;
    PRAGMA journal_size_limit = 8388608; PRAGMA temp_store = MEMORY; PRAGMA secure_delete = ON
    """

    /// Set besides on the connection that deletes many rows with no check of references, which is closed when that is
    /// done: up to 32 MB of pages are kept, not 2 MB. The check of all references at the end finds the rows named in
    /// no order, and would read most of their pages again and again (store.md §15.11).
    static let uncheckedPragmas = "PRAGMA cache_size = -32000"

    /// SQLite's own check of the file's structure.
    static let quickCheck = "PRAGMA quick_check"

    /// Copies the WAL into the database and empties it.
    static let checkpointTruncate = "PRAGMA wal_checkpoint(TRUNCATE)"

    /// How long erasing and the browser scrub wait for another connection's reads before they report that old pages may
    /// remain, and the wait every connection otherwise has (`SightDatabase`).
    static let shortBusyWait = "PRAGMA busy_timeout = 1000"
    static let usualBusyWait = "PRAGMA busy_timeout = 10000"

    /// Rebuilds the file so that deleted rows leave nothing behind.
    static let vacuum = "VACUUM"

    /// How many pages the database has, those only in the WAL so far included, how many of them are not in use, and how
    /// large each is: what a rebuild or a clearing needs room for.
    static let pageCount = "PRAGMA page_count"
    static let freePages = "PRAGMA freelist_count"
    static let pageSize = "PRAGMA page_size"

    /// Held for the length of that rebuild, whose copy is as large as the database: the copy is made in a file, and
    /// changed pages are written out past 2,000 (8 MB), and not past 20,000 as the system's SQLite does.
    static let rebuildPragmas = "PRAGMA temp_store = FILE; PRAGMA cache_spill = 2000"

    /// Puts both back to what every other statement runs with.
    static let usualPragmas = "PRAGMA temp_store = MEMORY; PRAGMA cache_spill = 20000"

    /// Held for the length of a clearing, which can change most pages of the file in one transaction: they are written
    /// out past 5,000 (20 MB). No page takes more room in the log for it. The second puts it back.
    static let clearingPragma = "PRAGMA cache_spill = 5000"
    static let clearedPragma = "PRAGMA cache_spill = 20000"

    /// The mark that such a rebuild is owed: the header's number for the application, which nothing else uses. 0 none,
    /// 1 for what was cleared, 2 for what went by its age (`CompactionReason`).
    static let compactionMark = "PRAGMA user_version"
    static let compactionOwed = "PRAGMA user_version = 1"
    static let compactionOwedByAge = "PRAGMA user_version = 2"
    static let compactionDone = "PRAGMA user_version = 0"

    /// A number of the connection that asks, which is another once any other connection has changed the file, and which
    /// its own changes leave as it is.
    static let othersVersion = "PRAGMA data_version"

    // MARK: - Series

    static let seriesLookup = """
    SELECT id, source FROM metric_series
    WHERE name = ? AND instance_kind = ? AND instance_index = ? AND instance_text = ? AND instance_truncated = ?
    """

    static let seriesInsert = """
    INSERT INTO metric_series (source, name, instance_kind, instance_index, instance_text, instance_truncated)
    VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING
    """

    static let seriesCount = "SELECT count(*) FROM metric_series"

    static let seriesIDs = "SELECT id FROM metric_series ORDER BY id"

    static let seriesWithSource = "SELECT id, source FROM metric_series ORDER BY id"

    static let seriesNamed = """
    SELECT instance_kind, instance_index, instance_text, instance_truncated FROM metric_series
    WHERE name = ? ORDER BY instance_kind, instance_index, instance_text, instance_truncated
    """

    /// Series with no row left in any tier.
    static let seriesDeleteEmpty = """
    DELETE FROM metric_series
    WHERE NOT EXISTS (SELECT 1 FROM metric_1h WHERE series = metric_series.id)
      AND NOT EXISTS (SELECT 1 FROM metric_15m WHERE series = metric_series.id)
      AND NOT EXISTS (SELECT 1 FROM metric_1m WHERE series = metric_series.id)
      AND id NOT IN (SELECT series FROM metric_1m_recent)
    """

    // MARK: - Minutes

    static let recentReplace = """
    INSERT OR REPLACE INTO metric_1m_recent (start, series, mean, lowest, highest, latest, readings, unknown)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
    """

    /// A minute in which no read was due. Never replaces a minute that has readings.
    static let recentMarker = """
    INSERT OR IGNORE INTO metric_1m_recent (start, series, mean, lowest, highest, latest, readings, unknown)
    VALUES (?, ?, NULL, NULL, NULL, NULL, 0, 0)
    """

    /// A late reading of a minute that is already sealed goes to the sealed table.
    static let sealedReplace = """
    INSERT OR REPLACE INTO metric_1m (series, start, mean, lowest, highest, latest, readings, unknown)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
    """

    static let sealedMarker = """
    INSERT OR IGNORE INTO metric_1m (series, start, mean, lowest, highest, latest, readings, unknown)
    VALUES (?, ?, NULL, NULL, NULL, NULL, 0, 0)
    """

    static let recentDeleteBefore = "DELETE FROM metric_1m_recent WHERE start < ?"

    /// Seals the minutes before a time: copies them into the series-ordered table. A minute already there is
    /// replaced, since the recent row is the newer write, unless the recent row only says no read was due and the
    /// sealed one has readings. A minute of a series that is not there would fail them all by its reference, and is
    /// left out.
    static let moveToSealed = """
    INSERT INTO metric_1m (series, start, mean, lowest, highest, latest, readings, unknown)
    SELECT series, start, mean, lowest, highest, latest, readings, unknown FROM metric_1m_recent
    WHERE start < ? AND series IN (SELECT id FROM metric_series) ORDER BY series, start
    ON CONFLICT (series, start) DO UPDATE SET
      mean = excluded.mean, lowest = excluded.lowest, highest = excluded.highest, latest = excluded.latest,
      readings = excluded.readings, unknown = excluded.unknown
    WHERE excluded.readings + excluded.unknown > 0 OR metric_1m.readings + metric_1m.unknown = 0
    """

    /// How many minutes sealing leaves out.
    static let recentOfNoSeries = """
    SELECT count(*) FROM metric_1m_recent WHERE start < ? AND series NOT IN (SELECT id FROM metric_series)
    """

    static let sealedMinutes = """
    SELECT start, mean, lowest, highest, latest, readings, unknown FROM metric_1m
    WHERE series = ? AND start >= ? AND start < ? ORDER BY start
    """

    static let recentMinutes = """
    SELECT start, mean, lowest, highest, latest, readings, unknown FROM metric_1m_recent
    WHERE start >= ? AND start < ? AND series = ? ORDER BY start
    """

    static let sealedDeleteBefore = "DELETE FROM metric_1m WHERE start < ?"

    /// The first minute stored at or after one time and before another, in either table. It is looked up series by
    /// series, since the sealed minutes are in no order of time. Both ends are asked for: a start that is text or bytes
    /// comes after every number, and one before any time there is comes first.
    static let firstMinuteBetween = """
    SELECT min(start) FROM (
      SELECT min(start) AS start FROM metric_1m_recent WHERE start >= ?1 AND start < ?2
      UNION ALL
      SELECT (SELECT min(start) FROM metric_1m WHERE series = metric_series.id AND start >= ?1 AND start < ?2)
      FROM metric_series)
    """

    // MARK: - Coarse tiers

    /// A bucket computed from the minutes now stored replaces the one that was there: the newer reading wins, as it
    /// does for minutes. A bucket whose minutes are gone is not computed, so its row stays (store.md §6).
    static let quarterReplace = """
    INSERT INTO metric_15m
      (series, start, mean, lowest, highest, latest, minutes, unknown_minutes, quiet_minutes)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT (series, start) DO UPDATE SET
      mean = excluded.mean, lowest = excluded.lowest, highest = excluded.highest, latest = excluded.latest,
      minutes = excluded.minutes, unknown_minutes = excluded.unknown_minutes, quiet_minutes = excluded.quiet_minutes
    """

    static let hourReplace = """
    INSERT INTO metric_1h
      (series, start, mean, lowest, highest, latest, minutes, unknown_minutes, quiet_minutes)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT (series, start) DO UPDATE SET
      mean = excluded.mean, lowest = excluded.lowest, highest = excluded.highest, latest = excluded.latest,
      minutes = excluded.minutes, unknown_minutes = excluded.unknown_minutes, quiet_minutes = excluded.quiet_minutes
    """

    /// Whether the store holds any row in a stretch of time, in any tier.
    static let anyRowBetween = """
    SELECT EXISTS (SELECT 1 FROM metric_1m_recent WHERE start >= ?1 AND start < ?2)
        OR EXISTS (SELECT 1 FROM metric_1m WHERE start >= ?1 AND start < ?2)
        OR EXISTS (SELECT 1 FROM metric_15m WHERE start >= ?1 AND start < ?2)
        OR EXISTS (SELECT 1 FROM metric_1h WHERE start >= ?1 AND start < ?2)
    """

    static let quarters = """
    SELECT start, mean, lowest, highest, latest, minutes, unknown_minutes, quiet_minutes FROM metric_15m
    WHERE series = ? AND start >= ? AND start < ? ORDER BY start
    """

    static let hours = """
    SELECT start, mean, lowest, highest, latest, minutes, unknown_minutes, quiet_minutes FROM metric_1h
    WHERE series = ? AND start >= ? AND start < ? ORDER BY start
    """

    static let quarterDeleteBefore = "DELETE FROM metric_15m WHERE start < ?"

    static let hourDeleteBefore = "DELETE FROM metric_1h WHERE start < ?"

    // MARK: - Gaps

    /// A gap the sampler merged from several keeps its start and reason, so it only ever grows its end.
    static let gapUpsert = """
    INSERT INTO metric_gap (source, start, finish, reason) VALUES (?, ?, ?, ?)
    ON CONFLICT (source, start, reason) DO UPDATE SET finish = max(finish, excluded.finish)
    """

    /// Compare the entire name, including any embedded NUL. Only a name the writer knows enters memory as a String.
    static let gapsOfSource = """
    SELECT start, finish, CASE WHEN reason COLLATE BINARY IN (?, ?, ?, ?) THEN reason END AS known_reason
    FROM metric_gap
    WHERE source = ? AND finish >= ? AND start < ? ORDER BY start, reason
    """

    /// And the gaps whose end is after the last time there is, as text and bytes are to SQLite: those have no age.
    static let gapDeleteBefore = "DELETE FROM metric_gap WHERE finish < ? OR finish > ?"

    // MARK: - Progress and clock

    static let progressRead = """
    SELECT pulled_through, moved_through, downsampled_through, retained_on, retention_reference,
           clock_last_store_time, clock_skew
    FROM metric_progress WHERE id = 1
    """

    /// The whole row, also where it is gone.
    static let progressWrite = """
    INSERT OR REPLACE INTO metric_progress (id, pulled_through, moved_through, downsampled_through, retained_on,
      retention_reference, clock_last_store_time, clock_skew)
    VALUES (1, ?, ?, ?, ?, ?, ?, ?)
    """

    // MARK: - Erasing

    /// Count every object, even SQLite's statistics. Keep text only where Sight wrote it and no migration rewrites
    /// it, including index predicates and expressions. flows-2 and flows-3 add columns, metrics-2 renames a rebuild.
    static let eraseSchema = """
    SELECT CAST(type AS BLOB), CAST(name AS BLOB), CAST(tbl_name AS BLOB),
           CASE WHEN type = 'table' AND name IN
                ('session', 'process', 'metric_gap', 'sqlite_sequence', 'grdb_migrations')
                THEN NULL ELSE CAST(sql AS BLOB) END
    FROM main.sqlite_schema ORDER BY type, name
    """

    /// Including STRICT, WITHOUT ROWID, and the hidden and generated columns that table_info omits.
    static let eraseColumns = """
    SELECT CAST(t.name AS BLOB), t.wr, t.strict, c.cid, CAST(c.name AS BLOB), CAST(c.type AS BLOB),
           c."notnull", CAST(c.dflt_value AS BLOB), c.pk, c.hidden
    FROM pragma_table_list AS t CROSS JOIN pragma_table_xinfo(t.name, 'main') AS c
    WHERE t.schema = 'main' AND t.type = 'table' ORDER BY t.name, c.cid
    """

    /// index_list includes the key of a WITHOUT ROWID table, which has no index row in sqlite_schema.
    static let eraseIndexes = """
    SELECT CAST(t.name AS BLOB), CAST(i.name AS BLOB), i."unique", i.origin, i.partial,
           x.seqno, x.cid, CAST(x.name AS BLOB), x."desc", CAST(x.coll AS BLOB), x.key
    FROM pragma_table_list AS t CROSS JOIN pragma_index_list(t.name, 'main') AS i
    CROSS JOIN pragma_index_xinfo(i.name, 'main') AS x
    WHERE t.schema = 'main' AND t.type = 'table' ORDER BY t.name, i.name, x.seqno
    """

    static let eraseReferences = """
    SELECT CAST(t.name AS BLOB), f.id, f.seq, CAST(f."table" AS BLOB), CAST(f."from" AS BLOB),
           CAST(f."to" AS BLOB), f.on_update, f.on_delete, f.match
    FROM pragma_table_list AS t CROSS JOIN pragma_foreign_key_list(t.name, 'main') AS f
    WHERE t.schema = 'main' AND t.type = 'table' ORDER BY t.name, f.id, f.seq
    """

    static let overwriteAnswers = "PRAGMA secure_delete = ON"

    /// Every vitals row, and where each job had reached. The schema stays.
    static let eraseVitals = """
    DELETE FROM metric_1m_recent;
    DELETE FROM metric_1m;
    DELETE FROM metric_15m;
    DELETE FROM metric_1h;
    DELETE FROM metric_gap;
    DELETE FROM metric_series;
    UPDATE metric_progress SET moved_through = NULL, downsampled_through = NULL, retained_on = NULL,
      retention_reference = NULL
    WHERE id = 1
    """
}
