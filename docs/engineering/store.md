# Metrics store

`Packages/SightStore` keeps vitals history beyond the sampler's hour in memory, so charts can show 1 h, 24 h, 7 d and 30 d (VIT-8), and keeps a year of it (NFR-5). This file is the store's design and its measurements. Ticket M1-09; the decisions behind it are in the M1-09 review (`../decisions.md`, once recorded).

The store is not wired into the app yet. The app does not run the sampler yet either, and the ticket that starts the sampler in the app also opens the store, under Application Support.

## 1. Shape

| Type | Package | What it is |
|---|---|---|
| `VitalsHistoryProvider` | SightVitals (`History/`) | The read side, as a protocol: what screens and demo mode use. No database, no GRDB |
| `RecordedHistory`, `HistoryBucket`, `BucketSummary`, `HistoryResolution`, `HistoryReadError` | SightVitals (`History/`) | The values it returns |
| `SightDatabase` | SightStore | The app's one database file: created, checked, migrated (§11). Later tables live in the same file |
| `MetricsStore` | SightStore | An actor: the single writer of the vitals tables, and a `VitalsHistoryProvider` whose reads run outside the actor |

`SightStore` may import `SightCore`, the model packages and GRDB. Nothing else may import GRDB, and the network filter and the helper can never link it: `Scripts/check-imports.swift` checks both (§12).

`SightVitals` already has an internal type named `MetricHistory` (the hour in memory), so the public result type is `RecordedHistory`.

## 2. Tiers and retention

| Tier | Table | Resolution | Kept | Serves |
|---|---|---|---|---|
| Memory | the sampler's rings | each read | 1 hour | live charts; the store's intake buffer (§5) |
| Minutes | `metric_1m_recent`, `metric_1m` | 1 minute | 48 hours | 1 h (60 buckets), 24 h (1,440) |
| Quarter hours | `metric_15m` | 15 minutes | 31 days | 7 d (672), 30 d (2,880) |
| Hours | `metric_1h` | 1 hour | 365 days | anything older than a month |

These are the defaults of `StoreRetention`, a configuration value. Each value is cut to its bounds, so every chart range keeps working: the minute tier from 25 hours to 7 days, the fifteen-minute tier from 8 to 366 days, the hourly tier from the fifteen-minute tier's value to five years. Gaps are kept as long as the hourly tier.

Retention never deletes a minute whose day has not been downsampled yet, and it measures age from a trusted reference, never from the wall clock directly (§7).

## 3. Tables

All times are Unix seconds, UTC. Buckets start on whole minutes, quarter hours and hours counted from the epoch. A value column is NULL when the bucket had no known reading, never zero. The SQL is in `StoreSQL+Schema.swift`, migration `metrics-1`.

| Table | Key | Holds |
|---|---|---|
| `metric_series` | `id`; unique (name, instance kind, index, text, truncated) | One row per metric: its source, name and instance. The instance text is observed and untrusted (§12) |
| `metric_1m_recent` | (start, series), `WITHOUT ROWID` | The newest minutes, at most about six hours, in time order |
| `metric_1m` | (series, start), `WITHOUT ROWID` | Sealed minutes, series by series |
| `metric_15m`, `metric_1h` | (series, start), `WITHOUT ROWID` | Coarse buckets |
| `metric_gap` | (source, start, reason), `WITHOUT ROWID` | Each source's gaps, as `ObservationGap` |
| `metric_progress` | one row | Where each job has reached, and the clock guard's state |
| `metric_clock_checkpoint` | running seconds | Wall-clock times seen while running (§7) |

A minute row holds `mean`, `lowest`, `highest`, `latest`, `readings` (known readings) and `unknown` (unknown readings). A coarse row holds the same four values and `minutes` (with a known reading), `unknown_minutes` (read, nothing known) and `quiet_minutes` (no read was due, §5). A minute or bucket with no row was not read at all.

**Why two minute tables.** Writing each minute straight into the series-ordered table dirties one page per series per commit: about 2.2 GB of WAL a day at 250 series in the plan's simulation, against about 90 MB for appending to a time-ordered table and sealing every six hours. §10 has the bytes the store really writes, checkpoints included. Reads take both tables; where a minute is in both, the recent row wins as the newer write, unless it only says no read was due and the sealed one has readings. Sealing follows the same rule.

There is no `metric_session_1m` (architecture §8): that is VIT-10, rolled up from per-process figures in M2, and per-process figures are not metrics (`../decisions.md` #28).

## 4. What a bucket keeps

The store does not know a metric's kind; nothing in the framework says it, and it is not needed. Every series keeps the same values and each kind reads the ones that mean something:

| Kind (by the naming rules in `vitals/README.md`) | Read as |
|---|---|
| Gauge, rate, share (`memory.used`, `….rate`, `….share`) | `average`, with `minimum` and `maximum` as the band |
| Counter (bare byte counts, `network.received`) | `last`. Bytes in a bucket are its `last` minus the previous bucket's; a value that went down means the counter started again, so that bucket's increase is unknown (rule 6) |
| State (`memory.pressure`, `battery.state`) | `maximum` (the worst state in the bucket) and `last` |

A minute's `average` is the mean of its known readings. A coarse bucket's `average` is the mean of its minutes' means, so a minute read every second does not outweigh one read every minute; `minimum` and `maximum` are over all its minutes, `last` is the last known reading of its latest minute with one. A value that is not a finite number counts as an unknown reading: SQLite cannot keep it and no metric means it.

`coverage` is the share of the bucket with a known reading: known readings over all readings for a minute; known minutes over the bucket's minutes less its quiet minutes for a coarse bucket. The divisor is never zero.

## 5. Intake

**The store reads the sampler's rings, not its update stream.** The rings hold an hour of every metric, so they are the store's buffer. A subscriber that falls behind loses updates with no count; the store does not subscribe, so it needs no count.

Once a minute, ten seconds after each minute closes (`MetricsStore.pullDelay`), `pull(from:)`:

1. takes each source from `capabilities()`, its metrics (§9), each metric's points from the start of the pull's window, and the source's gaps in the last hour;
2. turns every closed minute into one row per metric (§4), and the minute in progress waits;
3. writes the rows, the quiet minutes, the gaps and its progress in one transaction;
4. runs whichever job is due (§6).

**The window.** A pull reads from one minute before the previous pull's end. A minute already written is written again only if it gained readings, so a read that finished after its minute's pull is still taken. The limit that remains: a reading of minute *m* is stored if its read has finished by the second pull after *m* closes, about 70 seconds after the minute ends. A read that takes longer stays in the sampler's hour only. Reads take milliseconds today; M1-17 adds a read deadline.

**How points are stamped, and quiet minutes.** A point carries the wall-clock time its read began, taken at the sampler's wakeup, not its slot's time. Slots are whole seconds counted from when the sampler started, not aligned to the minute, and a wakeup may come up to 100 ms late (`VitalsSampler`'s wake tolerance) plus the actor's own delay. So a source on a 60-second rule usually gives one read a minute, but when its slots sit within that jitter of the minute's edge its reads land on either side of it, and minutes alternate between none and two. A source on a rule slower than a minute (allowed up to an hour) always leaves minutes with no read.

Such a minute is not unknown: no read was due. When a new point of a metric arrives at *t2* and its previous point was at *t1*, every minute strictly between them with no point gets a quiet row (no readings, no unknown) if both hold:

- *t2* − *t1* is less than twice the source's slowest interval (a late wakeup reads the slot it missed, so a read can come up to one interval late without a gap, while a skip of more than one slot is recorded as a gap);
- no gap of the source touches [*t1*, *t2*] (a gap of zero length counts).

A quiet minute reads back as `.noReadDue`, and a coarse bucket whose every minute was quiet is `.noReadDue` itself. A long stretch in which a source was simply not read (unavailable, or not watched with no slow rate) gets no quiet rows and stays `.unknown`, so a chart never draws a line across hours nobody measured. A quiet minute that a gap later turns out to overlap reads as unknown. Quiet rows never replace a minute that has readings.

**Unknown.** A bucket with no known reading, or with no row, reads back as `.unknown(.notReported)`. No `UnknownReason` says "not sampled"; `notReported` ("the provider knows this kind of fact but did not get it for this record") is the closest, and no word was added to SightCore.

**Gaps.** The sampler's gaps are kept as it gives them, keyed by source, start and reason, so a gap the sampler merged only grows its end. Two gaps only the store can know are added: on the first pull after a launch, a `notRunning` gap for each source from the last stored minute to its first new point; and if the store could not write for longer than the rings reach (a full disk, say), a `fellBehind` gap from where it stopped to the oldest minute the rings still hold whole.

**Many series.** The store keeps at most 5,000 series (`MetricsStore.seriesLimit`). A metric beyond that is not stored, and the refusals are counted and logged as a number.

**The timer** waits until ten seconds after the next minute closes, at least half a minute, with five seconds of leeway so the system can join the wakeup to another one: at most one wakeup a minute.

## 6. Jobs, the single writer and readers

Each job is one transaction, safe to run again after a crash, and runs in the store's actor after a pull.

- **Seal**, every six hours of UTC time: moves the minutes before then from `metric_1m_recent` into `metric_1m`, in series order.
- **Downsample**, once per finished UTC day, an hour after the day ends by the trusted reference (§7), so minutes judged quiet late still count: writes the day's fifteen-minute and hourly rows from its minutes, at most seven days per pull when catching up. `INSERT OR REPLACE`, so a rerun gives the same rows.
- **Retention**, once per UTC day by the trusted reference: deletes minutes older than 48 hours but never past the last downsampled day, fifteen-minute rows older than 31 days, hourly rows and gaps older than a year, and series with no rows left.
- **Erase** (`eraseAll()`, for Settings, security-privacy §4): deletes every vitals row and where each job had reached, then rebuilds the file (`VACUUM`) and empties the WAL, so nothing deleted is left in it.

The **single writer** is the `MetricsStore` actor; its writes go through GRDB's asynchronous write on GRDB's own queue, so nothing blocks Swift's shared pool. **Readers** use GRDB's `DatabasePool` (WAL): each read takes its own snapshot and never waits for the writer. A read sees a consistent pair of progress and tiers, because both come from the same snapshot.

Connection settings: `journal_mode=WAL`, `synchronous=FULL`, `foreign_keys=ON`, `journal_size_limit` 8 MiB, 4 KiB pages, no `auto_vacuum` (pages freed by retention are reused by the next day's rows).

## 7. A wrong clock

Retention and downsampling measure from `ClockState.reference`, never from the wall clock directly, so a clock set wrong by mistake cannot erase history. The reference follows the wall clock only once the wall clock has been vouched for, in one of two ways:

- the wall clock and the monotonic clock (`CLOCK_MONOTONIC`, which on macOS keeps counting while the Mac sleeps) have agreed for a day without a break, in this boot; or
- a wall-clock time was seen, and the store has since run for a day, summed over launches, without the wall clock going back past it (a checkpoint is kept at each launch and every hour of running).

The reference never goes back. A jump of more than a minute between the two clocks, in either direction, resets the first. A jump back also drops the checkpoints after the new time, so a time set forward by mistake and corrected within a day is never vouched for. A restart of the Mac resets the first, because the monotonic clock starts again, and the second carries on, so a Mac restarted every night still has its history trimmed, about a day of running late.

When the wall clock goes back past what was written, the store does what the sampler's rings do: the recent minutes from the new time on are deleted and the cursor moves back. That never reaches beyond `metric_1m_recent`. Sealing moves its boundary back with the clock.

What a jump costs, corrected within a day, and tested both ways (`ClockJumpTests`):

| Jump | Lost |
|---|---|
| Forward | Nothing. Minutes written at the wrong, future times stay until those times really come, and then the real minutes replace them |
| Back | At most the recent table's span (up to six hours of minutes) and the minutes written while the clock was wrong, which may replace sealed minutes at the same times. Fifteen-minute and hourly rows are never rewritten, because downsampling only moves forward |

A jump made while the app was not running is detected at the next launch if the Mac was not restarted in between (the two clocks are compared with the offset stored at the last pull). After a restart it cannot be told from time the Mac was off, and the second rule above is what protects history.

## 8. Durability and what a crash loses

One commit a minute, with `synchronous=FULL`. After a crash, at most the minute in progress and the one waiting for its commit are lost: **at most two minutes of readings**, which a `notRunning` gap then covers. A commit, seal, downsample or retention cut off part-way leaves nothing of itself: SQLite ignores WAL frames after the last whole commit.

Tested by:

- `CrashTests`: a writer process (`SightStoreCrashWriter`, test only) is killed with SIGKILL at random moments over four rounds on one database. After each, the database passes `integrity_check` and `foreign_key_check`, no minute is in both minute tables, everything the writer reported as committed is there, and at most the pull in progress is missing. The moments come from a seeded generator; the seed is printed on failure and `SIGHT_CRASH_SEED` repeats it.
- Copies of a database whose WAL is cut at several points inside one pull's transaction, and inside a seal. Each copy opens as it was before the cut transaction (or, for a seal, before or after it), whole.

Not tested, and not testable in CI: power loss and kernel panics. The window assumes the drive keeps what it was told to sync (`fullfsync` stays off).

Closing the database does not copy the WAL into the main file; the next open replays it. Nothing is lost either way.

## 9. What the store needs from the sampler (M1-20)

Two changes were asked of M1-20, as a small pull request of its own. Until they are on `main`, the store uses its fallbacks behind one seam, `ProviderSeam.swift`; switching is the one line noted on each function.

1. **Gaps cover the slots they stand for.** Today a failed read, a single skipped slot and a single late slot each give a gap of zero length. Fallback: each gap ends at the source's next point.
2. **`VitalsProvider.metrics(of:)`**, the metrics of a source that have points in the last hour. Fallback: the metrics of the source's newest sample and the ones the store saw in the last hour. It misses a metric that appeared and went away between two pulls.

Also assumed: the rings keep at least ten minutes. The store does not depend on a read deadline (there is none yet; M1-17).

## 10. Measurements

**Method.** Tests in `StoreMeasurementTests`, release build, on an Apple M5 Pro; nothing else about the machine is recorded. Every database is in a temporary folder, removed afterwards. A generated provider makes the readings from a formula: fractional shares and rates, whole byte counts, every 97th reading unknown. The year runs through the real pipeline (intake, sealing, downsampling, retention), pulling every 30 minutes of simulated time with one reading a minute per metric; a row's size does not depend on how many readings it sums up, and the pipeline is the same. Bytes written and CPU come from one more day at the real cadence: a pull a minute, every metric read every five seconds. Read times are for one metric of the 250: cold is the first read on a store just opened (new connection, empty SQLite cache); warm is the median and maximum of 20 reads. The system's file cache cannot be emptied without administrator rights, so a read from a cold disk is bounded by the pages it touches, not measured: about 41 leaf pages for 30 days of one series.

**Full year, 250 series, awake all day** (`SIGHT_MEASURE=store`, about ten minutes):

| | Figure |
|---|---|
| Database and WAL after the year | **235.6 MB** (main file 221.6 MB, of which 23.9 MB free pages; WAL 14.0 MB); 238.7 MB a day later. Budget: 300 MB |
| Rows kept | 720,000 minute, 720,000 fifteen-minute, 2,184,000 hourly (2,880, 2,880 and 8,736 per series: the coarse tiers trail by the day not yet downsampled) |
| Largest WAL seen | 15.8 MB, after the daily jobs. `journal_size_limit` cuts it back to 8 MiB when it is next reset |
| CPU | 3.9 s a day for intake and every job (one day at the real cadence) |
| Bytes written | 414 MB a day: 95 MB from the 1,440 pulls (about 66 KB each), 275 MB from the four seals (one with retention), 45 MB from downsampling |
| Simulating the year | 10.5 minutes |

| Range | Buckets | Cold | Warm median | Warm maximum |
|---|---|---|---|---|
| 1 h, minutes | 60 | 0.38 ms | 0.09 ms | 0.13 ms |
| 24 h, minutes | 1,440 | 1.14 ms | 0.86 ms | 0.97 ms |
| 7 d, quarter hours | 672 | 1.40 ms | 1.19 ms | 1.36 ms |
| 30 d, quarter hours | 2,880 | 2.67 ms | 2.33 ms | 2.47 ms |

Every read is one key range per series, so the times depend on the rows of that series, not on how many series there are, except the scan of the recent table, which holds at most six hours of every series.

**Bytes written, against the plan.** The plan estimated about 90 MB a day of WAL. That counted only what the per-minute commits and the seals append to the WAL. The measured 414 MB also counts the checkpoints that copy each page into the main file, and probably the operating system writing whole blocks for WAL frames that are not aligned to them (a frame is 24 bytes of header and a 4 KiB page); that last part is a likely explanation, not a measurement. Sealing dominates because it rewrites six hours of minutes into the series-ordered table. Sorting them in memory saves about 12% of that (32.4 MB a seal before, 28.7 MB after); a larger page cache made no difference. Per year, 414 MB a day is about 150 GB for 250 series on a Mac that is never off.

**Every CI run**: a year of 25 series, the fifteen-minute and hourly history written directly in the order downsampling writes it and four days through the real pipeline, must fit 8 MiB (the WAL's cap, which does not grow with the number of series) plus a tenth of the rest of the budget: 29.5 MB against 37.5 MB, in about 3 seconds. The four ranges are read cold and warm and must each take less than 50 ms.

**Per series and on a typical laptop.** A series kept for a year at the default retention holds 2,880 minute rows, 2,976 fifteen-minute rows and 8,760 hourly rows. Measured, a row costs about 54 bytes on disk and a series about **0.89 MB a year** in the main file (0.79 MB in its tables, the rest free pages that the next day's rows reuse). On a typical laptop, 130 series awake ten hours a day, a series keeps about 1,200 minute, 1,240 fifteen-minute and 3,650 hourly rows, about 0.33 MB a year: **about 45 MB** of tables, plus free pages and a WAL of up to about 16 MB. Bytes written scale the same way, to roughly 90 MB a day. These two laptop figures are worked out from the measurements, not measured.

## 11. Opening, migrations and the file

- **Permissions.** The folder is created for its owner only (0700). The file is created with mode 0600 before SQLite opens it, so SQLite gives its WAL and shared-memory files the same mode. A file that already existed is narrowed to 0600 after it passes its checks. Tested on all three files.
- **A file that cannot be used** is checked through a read-only connection first, which cannot change it: SQLite's `quick_check`, and whether it has migrations this version does not know (a newer version wrote it). A file that fails either, or is not a database, or cannot be opened, gives a typed `StoreError` and is left exactly as it was, byte for byte. The store never deletes or replaces a database on its own: later tables in the same file will hold things a person cannot get back.
- **Migrations** use GRDB's `DatabaseMigrator`. Each is named and its SQL is fixed text in `StoreSQL`. A released migration is never edited; a change is a new migration at the end of `StoreMigrations.identifiers`, with sample rows for it in `MigrationTests.sampleRows` and a new schema snapshot. The database is never erased because its schema changed.
- **Tests:** an empty database brought to the latest version (integrity, foreign keys, the pragmas); a database at each earlier version, with that version's sample rows, migrated to the latest with every row kept (today the list has one migration); the schema after the last migration compared with the committed snapshot (`Tests/SightStoreTests/Fixtures/schema-after-metrics-1.sql`), so editing a released migration fails; a newer, a damaged and a non-database file each refused and left untouched. From the first public release on, a fixture database made by each released version is committed and migrated in tests.

## 12. Observed text and SQL

- A series is keyed by name and instance. Interface, volume and UPS names come from `MetricInstance.named(ObservedString)` and are stored only as a bound argument in `instance_text`, with the truncation mark. They never appear in SQL text, file names or public log arguments; logs carry numbers only.
- Every statement is fixed text with `?` placeholders in `StoreSQL` (files named `StoreSQL*.swift`), and values travel only as bound arguments. `Scripts/check-sql.swift`, a step of `Scripts/check`, rejects in `Packages/SightStore/Sources`: an `sql:` argument that is not a member of `StoreSQL`; GRDB's ways of building SQL from Swift values (`literal:`, `SQL(`, `SQLRequest`, `SQLLiteral`, `SQLInterpolation`); `StoreSQL` declared or extended elsewhere; and, inside `StoreSQL`, an interpolation, a `+` outside a string, or a function or computed property. It first runs on two fixture files of deliberate mistakes and fails unless it reports exactly those.
- Names are never rebuilt from stored text (`../decisions.md` #28 (d)). `metrics(named:)` takes a name constant from the caller and returns the instances stored with it; a truncated instance name keeps its mark.
- Tests store made-up instance names with quotes, a semicolon and SQL keywords, a right-to-left override, an emoji, and more than 4 KiB of text, and read them back unchanged.

## 13. GRDB

| | |
|---|---|
| Package | GRDB.swift, `https://github.com/groue/GRDB.swift.git` |
| Version | 7.12.1, exactly (`exact:` in `Package.swift`; `Package.resolved` committed and checked by `Scripts/check-imports.swift`) |
| Commit | `ba709ef3c4976c5bde0eea7e997d6a7e31ac1c8d` (tag `v7.12.1`) |
| Released | November 30, 2026 (its changelog and the GitHub release) |
| License | MIT, copyright Gwendal Roué |
| SQLite | The system's. GRDB's `GRDBSQLite` target is a system library (`link "sqlite3"`, `#include <sqlite3.h>`); the SQLite shipped with macOS 27.2 is 3.54.0 |
| Its dependencies | None. Its manifest adds `swift-docc-plugin` only when the environment sets `SPI_BUILDER=1`, for the Swift Package Index's documentation builds; our builds never set it, and `Package.resolved` pins GRDB alone |

GRDB is used only for connections, the WAL pool, transactions, prepared statements and the migrator. No query builder, no records, no SQL interpolation (§12).

## 14. Limits and assumptions

- History is written once a minute, so a crash loses up to two minutes (§8), and a reading whose read finishes more than about 70 seconds after its minute ends stays in the sampler's hour only (§5).
- The size figures assume 250 series always awake; a real Mac with dozens of temperature sensors (M1-07, not built) scales them by the per-series figure.
- A metric that appears and goes away between two pulls is missed until M1-20 adds `metrics(of:)` (§9).
- Minutes written while the clock was wrong may replace real minutes at the same times (§7).
- The store does not judge a counter's increase per bucket; a reader works it out from `last` (§4).
