// SPDX-License-Identifier: Apache-2.0

extension StoreSQL {
    /// Migration `metrics-1`: the vitals history tables. Released migrations never change; a change is a new one.
    ///
    /// Times are Unix seconds, UTC. A value column is NULL when its bucket had no known reading, never zero.
    static let metrics1 = """
    CREATE TABLE metric_series (
      id INTEGER PRIMARY KEY,
      source TEXT NOT NULL,
      name TEXT NOT NULL,
      instance_kind INTEGER NOT NULL CHECK (instance_kind IN (0, 1, 2)),
      instance_index INTEGER NOT NULL DEFAULT 0,
      instance_text TEXT NOT NULL DEFAULT '',
      instance_truncated INTEGER NOT NULL DEFAULT 0 CHECK (instance_truncated IN (0, 1)),
      CHECK (instance_kind = 1 OR instance_index = 0),
      CHECK (instance_kind = 2 OR (instance_text = '' AND instance_truncated = 0)),
      UNIQUE (name, instance_kind, instance_index, instance_text, instance_truncated)
    );

    CREATE TABLE metric_1m_recent (
      start INTEGER NOT NULL,
      series INTEGER NOT NULL REFERENCES metric_series (id),
      mean REAL, lowest REAL, highest REAL, latest REAL,
      readings INTEGER NOT NULL CHECK (readings >= 0),
      unknown INTEGER NOT NULL CHECK (unknown >= 0),
      CHECK ((readings = 0) = (mean IS NULL)),
      PRIMARY KEY (start, series)
    ) WITHOUT ROWID;

    CREATE TABLE metric_1m (
      series INTEGER NOT NULL REFERENCES metric_series (id),
      start INTEGER NOT NULL,
      mean REAL, lowest REAL, highest REAL, latest REAL,
      readings INTEGER NOT NULL CHECK (readings >= 0),
      unknown INTEGER NOT NULL CHECK (unknown >= 0),
      CHECK ((readings = 0) = (mean IS NULL)),
      PRIMARY KEY (series, start)
    ) WITHOUT ROWID;

    CREATE TABLE metric_15m (
      series INTEGER NOT NULL REFERENCES metric_series (id),
      start INTEGER NOT NULL,
      mean REAL, lowest REAL, highest REAL, latest REAL,
      minutes INTEGER NOT NULL CHECK (minutes BETWEEN 0 AND 15),
      unknown_minutes INTEGER NOT NULL CHECK (unknown_minutes BETWEEN 0 AND 15),
      quiet_minutes INTEGER NOT NULL CHECK (quiet_minutes BETWEEN 0 AND 15),
      CHECK ((minutes = 0) = (mean IS NULL)),
      PRIMARY KEY (series, start)
    ) WITHOUT ROWID;

    CREATE TABLE metric_1h (
      series INTEGER NOT NULL REFERENCES metric_series (id),
      start INTEGER NOT NULL,
      mean REAL, lowest REAL, highest REAL, latest REAL,
      minutes INTEGER NOT NULL CHECK (minutes BETWEEN 0 AND 60),
      unknown_minutes INTEGER NOT NULL CHECK (unknown_minutes BETWEEN 0 AND 60),
      quiet_minutes INTEGER NOT NULL CHECK (quiet_minutes BETWEEN 0 AND 60),
      CHECK ((minutes = 0) = (mean IS NULL)),
      PRIMARY KEY (series, start)
    ) WITHOUT ROWID;

    CREATE TABLE metric_gap (
      source TEXT NOT NULL,
      start REAL NOT NULL,
      finish REAL NOT NULL CHECK (finish >= start),
      reason TEXT NOT NULL CHECK (reason IN ('notRunning', 'switchedOff', 'fellBehind', 'sourceFailed')),
      PRIMARY KEY (source, start, reason)
    ) WITHOUT ROWID;

    CREATE TABLE metric_progress (
      id INTEGER PRIMARY KEY CHECK (id = 1),
      pulled_through INTEGER,
      moved_through INTEGER,
      downsampled_through INTEGER,
      retained_on INTEGER,
      clock_offset REAL,
      clocks_agree_since REAL,
      running_total REAL NOT NULL DEFAULT 0,
      retention_reference REAL
    );
    INSERT INTO metric_progress (id) VALUES (1);

    CREATE TABLE metric_clock_checkpoint (
      running REAL NOT NULL PRIMARY KEY,
      wall REAL NOT NULL
    ) WITHOUT ROWID;
    """
}
