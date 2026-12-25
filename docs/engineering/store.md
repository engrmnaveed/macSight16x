# Metrics store

`Packages/SightStore` keeps vitals history beyond the sampler's hour in memory, so charts can show 1 h, 24 h, 7 d and 30 d (VIT-8), and keeps a year of it (NFR-5). This file is the store's design and its measurements. Ticket M1-09; the decisions behind it are in the M1-09 review (`../decisions.md`, once recorded). The tables of connections that M2-07 adds to the same file are outlined in §15, the person's answers about programs (M2-28) are in §16, and what the store leaves on the disk, and deleting it for an uninstall (M6-03), is in §18.

**In the app** (M1-10), live only: demo mode opens no store. The app opens the store at launch, off the main actor, at `Sight.sqlite` in a folder named for the app's bundle identifier in Application Support (`VitalsWiring.storeLocation`, from the `SightProduct` constants), feeds it from the sampler with `run(reading:)`, and closes it when the app quits, waiting for it at most two seconds ([architecture.md](architecture.md) §7). If the store cannot be opened, one log line names the failure's case (`StoreError`, which may be logged in the clear) and nothing else, and the app runs without history; the meter and the sampler's hour do not need it. Nothing in the app reads history yet: the meter and Glance read only the sampler's hour in memory. There is no control to erase it (E5).

## 1. Shape

| Type | Package | What it is |
|---|---|---|
| `VitalsHistoryProvider` | SightVitals (`History/`) | The read side, as a protocol: what screens and demo mode use. No database, no GRDB |
| `RecordedHistory`, `HistoryBucket`, `BucketSummary`, `HistoryResolution`, `HistoryReadError` | SightVitals (`History/`) | The values it returns |
| `SightDatabase` | SightStore | The app's one database file: created, checked, migrated (§11). Later tables live in the same file |
| `MetricsStore` | SightStore | An actor: the single writer of the vitals tables, and a `VitalsHistoryProvider` whose reads run outside the actor |
| `FlowStore` | SightStore | An actor over the same database: the single writer of the connection tables, whose reads run outside the actor (§15.7) |
| `ProgramAnswerStore` | SightStore | A value over the same database: the only reader and writer of what the person said programs are (§16) |
| `StoreFiles` | SightStore | The database's files by name, and deleting them for an uninstall (§18) |

`SightStore` may import `SightCore`, the model packages and GRDB. Nothing else may import GRDB: not the app, and never the network filter or the helper, which may import no third-party module at all. `Scripts/check-imports.swift` checks it (§12).

`SightVitals` already has an internal type named `MetricHistory` (the hour in memory), so the public result type is `RecordedHistory`.

## 2. Tiers and retention

| Tier | Table | Resolution | Kept | Serves |
|---|---|---|---|---|
| Memory | the sampler's rings | each read | 1 hour | live charts; the store's intake buffer (§5) |
| Minutes | `metric_1m_recent`, `metric_1m` | 1 minute | 48 hours | 1 h (60 buckets), 24 h (1,440) |
| Quarter hours | `metric_15m` | 15 minutes | 31 days | 7 d (672), 30 d (2,880) |
| Hours | `metric_1h` | 1 hour | 365 days | anything older than a month |

These are the defaults of `StoreRetention`, a configuration value, which takes them from `KeptRecord` in `SightCore`: the one list of how long each thing is kept (§15.11). Each value is cut to its bounds, so every chart range keeps working: the minute tier from 25 hours to 7 days, the fifteen-minute tier from 8 to 366 days, the hourly tier from the fifteen-minute tier's value to five years. Gaps are kept as long as the hourly tier.

Retention never deletes a minute whose day has not been downsampled yet. It measures age by store time, which a wrong wall clock does not move (§7), and one run moves its cut at most two days.

## 3. Tables

All times are Unix seconds, UTC, in store time (§7). Buckets start on whole minutes, quarter hours and hours counted from the epoch. A value column is NULL when the bucket had no known reading, never zero. The SQL is in `StoreSQL+Schema.swift`, migration `metrics-1`.

| Table | Key | Holds |
|---|---|---|
| `metric_series` | `id`; unique (name, instance kind, index, text, truncated) | One row per metric: its source, name and instance. The instance text is observed and untrusted (§12) |
| `metric_1m_recent` | (start, series), `WITHOUT ROWID` | The newest minutes, at most about six hours, in time order |
| `metric_1m` | (series, start), `WITHOUT ROWID` | Sealed minutes, series by series |
| `metric_15m`, `metric_1h` | (series, start), `WITHOUT ROWID` | Coarse buckets |
| `metric_gap` | (source, start, reason), `WITHOUT ROWID` | Each source's gaps, as `ObservationGap` |
| `metric_progress` | one row | Where each job has reached, retention's reference, and store time's state (§7) |

A minute row holds `mean`, `lowest`, `highest`, `latest`, `readings` (known readings) and `unknown` (unknown readings). A coarse row holds the same four values and `minutes` (with a known reading), `unknown_minutes` (read, nothing known) and `quiet_minutes` (no read was due, §5). A minute or bucket with no row was not read at all.

**Why two minute tables.** Writing each minute straight into the series-ordered table dirties one page per series per commit: about 2.2 GB of WAL a day at 250 series in the plan's simulation, against about 90 MB for appending to a time-ordered table and sealing every six hours. §10 has the bytes the store really writes, checkpoints included. A minute is written to one of the two tables: a late reading of a minute already sealed goes to the sealed table, and a test checks that such a minute reads once. A minute can be in both only when store time, after moving back (§7), reaches minutes it had sealed before; the recent row is then the newer reading, reads prefer it, and sealing replaces the older one. Reads take both tables.

There is no `metric_session_1m` table here: that is VIT-10, rolled up from per-process figures in M2, and per-process figures are not metrics (`../decisions.md` #28).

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

Everything the intake does is in store time (§7). The sampler's points and gaps carry the wall-clock time, so they are shifted by the wall clock's difference from store time, which is normally none.

Once a minute, ten seconds after each minute closes (`MetricsStore.pullDelay`), `pull(from:)`:

1. takes each source from `capabilities()`, its metrics (§9), each metric's points from the start of the pull's window, and the source's gaps in the last hour;
2. turns every closed minute into one row per metric (§4), and the minute in progress waits;
3. writes the rows, the quiet minutes, the gaps and its progress in one transaction;
4. runs whichever job is due (§6).

**The window.** A pull reads from one minute before the previous pull's end. That minute is written again only if it gained readings, so a read that finished after its minute's pull is still taken. Nothing older is ever written again, so a row is only ever replaced by a newer reading of the same minute. After a launch or a jump of the wall clock, nothing is read again across it. The limit that remains: a reading of minute *m* is stored if its read has finished by the second pull after *m* closes, about 70 seconds after the minute ends. A read that takes longer stays in the sampler's hour only. Reads take milliseconds today; M1-17 adds a read deadline.

**How points are stamped, and quiet minutes.** A point carries the wall-clock time its read began, taken at the sampler's wakeup, not its slot's time. Slots are whole seconds counted from when the sampler started, not aligned to the minute, and a wakeup may come up to 100 ms late (`VitalsSampler`'s wake tolerance) plus the actor's own delay. So a source on a 60-second rule usually gives one read a minute, but when its slots sit within that jitter of the minute's edge its reads land on either side of it, and minutes alternate between none and two. A source on a rule slower than a minute (allowed up to an hour) always leaves minutes with no read.

Such a minute is not unknown: no read was due. When a new point of a metric arrives at *t2* and its previous point was at *t1*, every minute strictly between them with no point gets a quiet row (no readings, no unknown) if both hold:

- *t2* − *t1* is less than twice the source's slowest interval (a late wakeup reads the slot it missed, so a read can come up to one interval late without a gap, while a skip of more than one slot is recorded as a gap);
- no gap of the source lies between them or touches either of them. A gap covers the slots it stands for, from the start of the first missed slot to the start of the next. One that only touches a read still breaks the quiet run, so a chart breaks its line rather than draw across a miss.

A quiet minute reads back as `.noReadDue`, and a coarse bucket whose every minute was quiet is `.noReadDue` itself. A long stretch in which a source was simply not read (unavailable, or not watched with no slow rate) gets no quiet rows and stays `.unknown`, so a chart never draws a line across hours nobody measured. A quiet minute that a gap reported later overlaps reads as unknown, and the coarse tiers count it as missing, so the same stretch is unknown at every resolution. Quiet rows never replace a minute that has readings.

**Unknown.** A bucket with no known reading, or with no row, reads back as `.unknown(.notReported)`. No `UnknownReason` says "not sampled"; `notReported` ("the provider knows this kind of fact but did not get it for this record") is the closest, and no word was added to SightCore.

**Gaps.** The sampler's gaps are kept as it gives them, keyed by source, start and reason, so a gap the sampler merged only grows its end. Two gaps only the store can know are added: on the first pull after a launch, a `notRunning` gap for each source from the last stored minute to its first new point; and if the store could not write for longer than the rings reach (a full disk, say), a `fellBehind` gap from where it stopped to the oldest minute the rings still hold whole.

**Many series.** The store keeps at most 5,000 series (`MetricsStore.seriesLimit`). A metric beyond that is not stored, and the refusals are counted and logged as a number.

**The timer** waits until ten seconds after the next minute closes, at least half a minute, with five seconds of leeway so the system can join the wakeup to another one: at most one wakeup a minute.

**A pull does not wait long for the database.** A clearing, the week's deletion or a rebuild of the files can have the writer for minutes (§15.8, §15.11). A pull of the loop waits ten seconds for it, all its transactions together (`MetricsStore.writerWait`), and is then given up for good: when its turn comes nothing is done, so it never writes beside what comes after it. It counts as one that failed. The sampler keeps an hour, so the next pull that has its turn takes every minute since. Only where the writer is held for longer than that does a `fellBehind` gap stay (above).

**What else is done once a minute** hangs on the same timer (`run(reading:afterEachPull:)`): the app has the pipeline write what waits (§15.9), then its pages read, and then the jobs of the connections run (§15.10). The work begins when a pull is over, also one that failed, and the next pull waits for it, for fifteen seconds at the most (`MetricsStore.workWait`). With both waits run out the next pull is still the next minute's.

Work that takes longer is not cut off, and neither the pulls nor the next minute's work wait for it; the log says so. So something in it that never comes back ends neither, and the pages are told while the week's deletion goes on, which is itself one of the jobs. Each thing in the work therefore needs a limit of its own, or does nothing while it is already under way, as the jobs do. Jobs that go on beside a pull are safe: they do nothing before store time is settled, and a pull that begins after that moves nothing that is stored (§7). When the loop is ended, what still goes on is cancelled and waited for. Nothing in the app gives it any work yet.

## 6. Jobs, the single writer and readers

Each job is one transaction, safe to run again after a crash, and runs in the store's actor after a pull, by store time.

- **Seal**, every six hours: moves the minutes before then from `metric_1m_recent` into `metric_1m`, in series order.
- **Downsample**, once per finished UTC day, an hour after the day ends, so minutes judged quiet late still count: computes the day's fifteen-minute and hourly rows from the minutes stored, at most seven days per pull when catching up. A computed bucket replaces the one that was there: the newer reading wins, as it does for minutes. A rerun after a crash computes the same buckets from the same minutes. A bucket with no minutes left is not computed, so its row stays; one some of whose minutes retention has already removed is computed from those left.
- **Retention**, once per UTC day: deletes minutes older than 48 hours but never past the last downsampled day, fifteen-minute rows older than 31 days, hourly rows and gaps older than a year, and series with no rows left. The coarse tiers and gaps are measured from a reference that never goes back and moves at most two days a run. Minutes are measured from store time itself, so the minute table stays bounded whatever the clock does; what they lose is detail the coarse tiers already hold.
- **Erase** (`eraseAll()`, for Settings, security-privacy §4): deletes every vitals row and where each job had reached, and sets the intake's cursor to the current minute, so the next pull does not bring back the sampler's hour. The same transaction marks a compaction as owed, and the erase then runs it (§15.8): it rebuilds the file (`VACUUM`) and empties the WAL.
  - *It throws only when nothing was erased,* as when its caller is cancelled before the rows are deleted. After that it runs to its end, whatever becomes of the caller, and answers when the files are done with: `.erased` when they hold nothing of what was deleted; `.oldPagesMayRemain` when there was too little room to rebuild them, a read by another process kept the WAL from being emptied for about two seconds, or a quit gave the rebuild up. The compaction is then still owed. It runs when the database is next opened, or earlier where Sight stores connections (§15.8).
  - *Reads go on while the file is rebuilt,* and find no vitals: the rows were deleted in a transaction that ended before. Only the emptying of the WAL waits for the reads under way, and new ones wait for it. So the erase says that it is done only when the reads that began before it are over. Other writes wait for all of it.
  - *A pull or a job that was under way brings nothing back.* Each writes only where the progress row still says what it went out from, and looks in the transaction it writes in. The erase changes that row, so what was read before it is dropped, and the next pull takes the minutes since.
  - *Nor do the pulls after it.* The sampler still holds its last hour, and a pull looks back into it: to the start of the minute the erase falls in, a minute further for late readings, and the whole hour for gaps. So the erase also sets the time before which nothing is taken: its own. The row of the minute it falls in is made only of the readings since. They may be few, and where there are none that minute has no row and reads as not known. It is not recorded as a time when Sight did not run.
  - *A clock set back after it.* Where the wall clock is set back to before the erase, the time before which nothing is taken moves back with it, or nothing would be recorded until the clock came there again. In the hour after an erase, gaps and readings from before it can come back that way: all that the sampler still holds of a metric it reads no more, such as an interface that went away, and now and then one reading of a metric that it still reads. A little more can come back where connections are stored: for an erase five minutes after a start and a clock set back by ten minutes then, 61 readings and not 13. Clearing the sampler's hour in memory once this erase has ended closes it (`VitalsWiring.erase(_:)`, [architecture.md](architecture.md) §6.4): from then on the sampler holds nothing from before. What is left is the time the erase itself takes, mostly the rebuild of the file, if the clock is set back during it. The control that erases gives this erase to that door, which runs it first and leaves the hour where it throws, as then nothing was erased; nothing in the app calls either yet.
  - *Cut off* by a crash, a kill or a quit once the rows are deleted, it is finished at the next start, before anything reads.
  - *How long:* the rebuild took 10 seconds for a file of 1.1 GB and 61 for one of 4.5 GB, on a very busy Mac, and the emptying 0.02 and 0.10 (§15.11). The emptying takes up to about two seconds where another process reads the file. These were measured with the compaction of the connections, which is the same code, and not with an erase of the vitals.
  - ***A quit gives the rebuild up,*** as it does for the connections (§15.8), and the mark makes the next start finish it. The flow store is told of the quit, and tells the database, which knows of every rebuild under way, whichever store began it (`SightDatabase.prepareToQuit(rebuilding:)`). Cancelling whoever called the erase does not cut one short. The app's quit gives everything two seconds in all (`VitalsWiring.stop(within:)`). Nothing in the app calls this erase yet.

  What it cannot promise: an SSD may keep old blocks until it reuses them, and no program can reach those. The disk's own encryption (FileVault) is what protects them.

The **single writer** is the `MetricsStore` actor; its writes go through GRDB's asynchronous write on GRDB's own queue, so nothing blocks Swift's shared pool. One pull runs at a time: another that is asked for meanwhile does nothing. **Readers** use GRDB's `DatabasePool` (WAL): each read takes its own snapshot and never waits for the writer. A read sees a consistent pair of progress and tiers, because both come from the same snapshot.

**What needs the file to itself** waits for the reads under way, and every new read waits for it: emptying the WAL after something was cleared, compacted or erased (§15.8), and cleaning up after an answer (§16). All of it goes through one function, `DatabasePool.alone(_:)`, and is short; a rebuild of the file is not done there.
- *Why not GRDB's own `async` barrier:* it begins on a concurrent queue, and macOS gave such a queue no thread while Swift's shared pool was full of tasks at the priority of what a person waits for. It did not matter that each task gave way every millisecond. On a Mac with 15 cores another task began within some milliseconds, and the barrier only when the pool was left free, after two minutes in the test. A read asked for after it stood behind it as long. In three whole runs of the store's tests, which have hundreds of databases open at once, the longest wait was 18 to 20 seconds.
- *What the app could have met:* an opening, a scrub or an erase that waits, and pages that stand still meanwhile, in a moment in which as many tasks are at work as the Mac has cores. It was not seen in the app.
- *What holds now:* `alone(_:)` calls GRDB's synchronous barrier from a serial queue made for that call. Such a queue got a thread each time while the pool was full. In the same three runs the longest wait was 1.6 to 2.5 seconds, nearly all of it until there was a thread, when hundreds asked for one in the same moment. The app has one database, with three stores that can ask. `DatabasePoolAloneTests` fills the pool and asks for each of them, and for a read behind one.
- *What still waits for the pool:* a read's own steps, like any task's, and giving its connection back. So behind a read under way the file is free only once the pool has had a turn for it.
- *A cancelled task* is refused. So the WAL of a file that is already rebuilt is emptied in a task of its own: a quit that comes then does not throw the whole rebuild away (§15.8). Once the emptying was called for, a cancel does not stop it.

Connection settings: `journal_mode=WAL`, `synchronous=FULL`, `fullfsync=OFF`, `checkpoint_fullfsync=ON` (§8), `foreign_keys=ON`, `journal_size_limit` 8 MiB, `temp_store=MEMORY` (a file for the length of a compaction, §15.8), `secure_delete=ON` (what is deleted is overwritten, §15.8), 4 KiB pages, no `auto_vacuum` (pages freed by retention are reused by the next day's rows).

## 7. A wrong clock

The store keeps its own time, store time, because the wall clock can be wrong and can be changed at any moment (condition 1 of the M1-09 review). This section says what store time does, and what a wrong or changed clock still costs. The store promises nothing beyond it.

There is one store time for the whole database. `MetricsStore` takes its steps, once a minute at each pull, and saves them; the flow tables (§15) go by the same one. `SightDatabase.storeTime` says what it is now, and whether it is settled.

**At each start.** Nothing about the monotonic clock is kept from one run of the app to the next: only store time and the skew (wall clock minus store time) are saved. The store cannot tell a restart of the Mac from a relaunch of the app, and treats every start the same way:

- If the wall clock is at or past the last store time, store time takes it.
- If it is behind, store time takes it only where that puts store time on no history: the store holds no row, in any tier, in the 48 hours after the wall-clock time, and that time is not so far back that the fifteen-minute tier's retention would delete what is recorded there. The connections are history too: no provider run of an earlier start may stand there either (below). Otherwise store time carries on from the last store time, and reads use the skew. The time the app was not running is not added.
- For fifteen minutes after a start, a change of the wall clock of any size is followed as a correction, forward or back, under the same rule when it would move store time back; this is when a network time correction usually comes. During those minutes the store writes no readings and runs no job; it saves only its clock. The sampler keeps an hour, so the readings of those minutes are written when the window ends, if the app is still running then. The first run ever has no history to protect and does not wait.
- So a crash, a kill or a quit in the first fifteen minutes after a start loses every reading since that start, and a run shorter than fifteen minutes stores no readings at all. A clean stop writes nothing more than a crash does: `close()` closes the database and the pulls stop.
- When store time moves back, every job starts again from there: the intake writes from that minute, sealing and downsampling resume, and retention runs at once. Retention's reference never goes back.

**Within a run.** After the start, store time advances with the monotonic clock until the app quits. It is `CLOCK_MONOTONIC_RAW`, which clock_gettime(3) documents as unaffected by frequency or time adjustments and, unlike `CLOCK_UPTIME_RAW`, as counting while the Mac sleeps. **Verify** on the test Mac that setting the wall clock by hand does not move it. Running at the hardware's own rate, it drifts slowly from the wall clock, and store time absorbs that drift:

- Where the two clocks differ by a minute or less, store time moves toward the wall clock, but never below its last value, and by at most a minute for each hour since the start, forward and back together.
- Where they differ by more, the wall clock jumped, and store time does not follow it. Rows are stamped, sealed, downsampled and retained by store time. The sampler's points and gaps are moved from the wall clock to store time by the skew, and reads are asked and answered in wall-clock time, moved the same way.

A pull at which store time left its monotonic course, or the skew changed, by more than two seconds counts as a jump. The intake then reads afresh: the minute before is not read again, and no run of quiet minutes is drawn across the jump. The sampler stamps each reading with the wall clock when it is taken, and its ring drops the readings stamped at or after a newer one. So when the skew has changed, everything the sampler stamped before that pull is earlier than the pull's wall-clock time and everything after is later, and the store takes nothing stamped before it: moved by the new skew, those readings and gaps would land at the wrong time.

What a jump within a run costs:

- When the skew changed, the readings since the last minute taken are dropped: about 70 seconds when pulls are on time, more when the pull came late. No gap is written for them; that stretch reads as unknown at every resolution, never as minutes when no read was due.
- A change of two seconds or less is not a jump, so readings can be placed up to two seconds from where store time had them.
- Reads use the skew saved at the last pull, so for up to a minute after a jump a chart is moved by the jump.
- A read rounds the skew to a whole number of buckets of the resolution asked, so buckets stay on whole UTC minutes, quarters and hours. While the two clocks disagree, a value can sit up to half a bucket from its true time. How far history is recorded is moved by the skew rounded to whole minutes, at every resolution, in a history read and in `recordedThrough()` alike.

**The connections, while store time may still be corrected.** Readings wait for the end of the fifteen minutes. Connections do not: they are written at once, or a program that ends Sight every fourteen minutes would leave an empty record. So a correction moves them.

- *Two times.* The pipeline (§15.9) goes by a clock of its own, `MetricsStore.flowClock(appStarted:elapsed:sleep:)`: store time as it was at the start, carried on by the monotonic clock, which no correction moves and which never goes back. `FlowStore` moves what it is handed to store time as it writes it, and back when it says what was left open.
- *When Sight started.* The clocks take their first step after the database is opened, and that can take minutes (§15.8). So the app says how long ago it started, and this start's stretch begins there: what is said of those minutes (§15.9) moves with the rest. It never reaches back over anything that is stored. Where the clock was set back and an earlier run stands there, Sight counts as started just after that.
- *The move.* A pull that follows a correction of more than two seconds moves what this start has written of the connections by as much, in the transaction that saves the clock: runs, connections, gaps, minutes of coverage, sessions, and the first and last sightings of actors, destinations and contacts. All of it is done or none, and nothing is left to do for a later start, whatever cuts this one off. A connection that moves takes a new revision, so a reader that follows the store meets it again, and the next revision only goes up.
- *By whole seconds.* The move is a whole number of seconds, so that times that were equal still are, and minutes of coverage move by the nearest whole number of minutes. A stored time can therefore be up to two seconds from where the corrected clock would have put it, and a minute of coverage one minute.
- *No job before it is settled.* `FlowStore.runJobs(at:)` does nothing until the fifteen minutes are over: until a pull after them is saved, or, where none can be, until half an hour after the start. So no roll-up counts, and no retention deletes, what may still move, and connections are deleted at their age whatever becomes of the pulls. The runs of this start are then marked as settled (`flow_run.offset_settled`), and those that are opened later are marked as they are opened.
- *Back only onto clear history.* Store time moves back only where no provider run of an earlier start stands between where the first of this start's rows would land and 48 hours after the wall-clock time, and not to before what the connections' retention keeps (30 days). This start's own rows are no history: they move with it.
- *What is settled or counted never moves.* What moves is found by its time, since an actor, a destination and a first contact do not say which start wrote them. A start that is behind can stand just before an earlier run, and then come to where that run is. So a correction, forward or back, is followed only where no earlier run lies among what would move, but for one that lies there whole, is not settled, has no settled run after it, and was not counted by a roll-up. Such a run moves along, unless this start stands in the middle of it: what gives way ends where this start began, so it would be torn in two. In any other case nothing moves. *The price:* store time, for the readings too, stays off by that correction for as long as Sight runs. Where this start was behind, the next one is right. Where it was ahead, held by what is stored ahead, the next one carries on after that too, and so does each one until the clock has passed it (cost 1 below). It takes a clock that puts a start two days or more behind what is stored, or an earlier run that was stored ahead, and then a correction once the two have met.
- *Runs that never settled give way.* If Sight ran for less than fifteen minutes with its clock ahead, nobody can say later by how much it was wrong. For the first ten minutes of the next start its rows count as history, as any do: where they stand within 48 hours after the wall-clock time, store time carries on after them. By then the clock has had time to be put right. If it still says an earlier time it is believed, and the earlier rows are moved back with this start's and as far: where it carried on right after them, they end where the clock says it began, and else as far before it as they stood. Their order and their distances stay. Only runs begun since the last settled one give way, and only if no roll-up counted them. Where another stands in the way nothing moves, and store time carries on. The readings the sampler took before that pull are dropped, as at any change of the skew.
- *They come back, if it was this start's clock that was wrong.* Until this start's time is settled, what gave way moves with it: back with every correction back, and forward as far as where it stood and no further. After twenty short runs with the right clock and a start that is three hours behind for eleven minutes, all twenty stand where they were written. They are not marked as settled, but nothing from before a settled run gives way again.
- *After the last pull.* The pipeline writes between two pulls. So a start that carries on does so from a moment after the last thing the last run stored, where that is up to fifteen minutes past the last store time that was saved. That is not always how far the run was read: a crash can leave connections stored that were seen after one that was still held (§15.9), and the run is never read past that one. So a start whose clock says an earlier time than the last one that was saved does not go back to before anything that is stored within the two days after that. And it ends the run at the last moment that is stored under it, by which the corrections after that go.
- *First sightings.* A start that is behind for a while is the first to see everything it sees, until it is put right. So when a correction takes a start, or a run that gave way to it, past an earlier run, forward or back, the first sightings of what it saw or heard of are taken again from the connections, the first contacts and the sessions that are stored, and so is the time since which first contacts are known.

What this leaves:

- *A start whose clock is two days or more behind what is stored*, onto clear history, and is then put right. Its rows begin before those of the start before it, so its `notRunning` gap has no length, and an actor or a destination both starts saw keeps the later of its two last sightings. The correction moves what the start wrote. It does not lengthen that gap, nor what ended inside it, nor raise those last sightings until the next connection does. That Sight was not looking still shows: there is no run and no minute of coverage for that time.
- *An agent's session that was heard of before it connected.* The session feed (§15.9) tells of a session as soon as it is recognized, often before its first connection, and only the session's own row says when that was. If the session still goes on when a start that is behind hears of it, that start puts its own, earlier time there. Once the start is put right, the session counts as first seen at its first connection that is stored, or, where it has made none, when this start heard of it. So does the agent, where nothing older of it is stored. Someone who looks then sees the agent begin later than it did: by the time it was running before it connected, or, for one that never connected, by all the time before this start. Nothing it connected to is missing.
- *A short run that gives way twice.* It gives way as far as the start it stood behind goes back, whatever lies between the two. Take a run whose clock was an hour ahead, which gave way to a start with the right clock. If that clock is then set three hours ahead for a minute, the short run comes back as far as where it was written and no further. When the clock is right again it goes back by the whole three hours, and ends two hours before its true time. It takes a clock that was wrong in two starts, one after the other.
- *Runs with the right clock that gave way to a start whose clock was wrong for as long as it could be corrected*, because Sight quit before the clock was put right, or because the fifteen minutes were over. They stay as far back as that clock was behind.
- *What a crash left after the last connection of its run*, in the seconds in which one more was held: a session that was heard of, or a program that exited. Neither says which run it is of. If a correction puts the next start to just before it, the next correction takes that one time along. No connection moves, and nothing that is counted.
- *A crash, and then more than 20,000 connections changed before the pipeline opens its runs*, as by a long clearing for a changed list of browsers (§15.8). The last moment stored under the old run is looked for only among the 20,000 connections that changed last. If it is not there, the run ends at how far it was read, and a correction can take along what was stored after that, settled and counted as it may be.
- *A run whose clock was an hour ahead for fifteen minutes or more.* Its time is settled, wrong as it is, and it does not give way. A start with the right clock a minute later carries on after it, 59 minutes ahead for as long as Sight runs, and the readings with it (cost 1 below). A run of 9 to 14 minutes with the same clock is moved back, and the next start is right.
- *A correction back that a run just behind refuses* holds the readings too. Without that run they would have followed it.
- *A run of less than fifteen minutes whose clock was more than two days ahead.* It does not stand in the way of the next start, which takes the right clock at once and leaves it there. Its connections stay ahead, as the readings of a longer run do (cost 1 below).
- *A connection stored while a pull that corrects the clock waits.* The pull reads the clock, and may then wait for the database: the Mac sleeps just there, or another write is long. What was seen up to a minute after that reading moves. What was seen later and is stored before the pull is, does not, and stays wrong by the correction for good.
- *No correction before the last run is ended.* The pipeline does that as it opens its runs. Until then nobody has said where the last run ended, and a correction could take along what a crash left after the moment it was read to, settled and counted as it may be. Nor could what was left open be ended where it belongs: that would be where this start began by the corrected clock, which can be days after it was last seen. So while the last run of a provider has no end, a pull takes its readings by the clock that nobody can set and follows no correction of more than two seconds. The next one asks again, for as long as the fifteen minutes last. The first step of a start is no correction and is taken as ever. The store holds this by itself, whatever the app does.
  - *The price.* A start whose pipeline opens later than that, or never does, stays off by the correction for as long as it runs. So do its readings, which go by the same store time, and the wrong times stay in what it wrote. Where the clock was behind, the next start is right. Where it was ahead, the next one carries on after what is stored ahead, and so does each one until the clock has passed it (cost 1 below). With a clock that was an hour ahead, a start a minute later was still 59 minutes ahead, and one two hours after that was right. What a person is shown goes by the Mac's clock all the same: the charts (above), and the day's connections (§15.12).
  - *A last run that this version cannot read* never gets an end. It holds that one start, since the next has a later run of the same provider. In a damaged file its provider can read as one that Sight never has. No later run of that provider comes then, and every start is held, for as long as the row is kept.
  - *After an erase* there is no earlier run. The numbers of the runs begin again, so a run that is opened after it can have one that an earlier start's run had. It is this start's all the same, and holds nothing.
- *The order the app has to keep.* The pipeline asks for its clock at the start, which takes the first step of the store's if no pull has, and opens its runs before the next pull, so that the first correction is followed when it comes. That opening waits for the clearing at a start (§15.8). The jobs are called after a pull, never before the first, and in one loop with the pulls, never on a timer of their own. A pull that read the clock within the fifteen minutes, and then waited, can still move what is stored. Jobs that ran beside it once half an hour had gone by would have counted that already. The piece that wires the app holds both with a test.
- *What was seen before Sight started.* A sighting from before that is taken for an earlier start's, and no correction moves it. So the app makes the connection providers and the session feed once it has the pipeline's clock. A provider with exact times can also name a connection that began before Sight did; the piece that wires the content filter has to say what a correction does to those.
- *A run has one difference between store time and the provider's* for as long as it lasts (§15.9). The drift that store time takes in later is not applied to it. Where that drift is backward, the pipeline's clock stands still until store time has passed it, for a minute at most in an hour.
- *The provider's clock.* That the monotonic clock of the providers' streams (`ContinuousClock`) runs with `CLOCK_MONOTONIC_RAW` is not measured. **Verify** on the test Mac, over a day with sleep. Nor is how fast it and the Mac's wall clock come apart, by which starts of sessions go untold (§15.12): the same measurement, over some days.

**What a clock that is wrong when the app starts can cost**, and only when it is still wrong at the end of the fifteen minutes. Each lasts until a start with the right clock is taken, and is bounded by how long the app runs that way:

1. **Ahead.** The readings of that run are stamped ahead. Retention moves its reference at most two days a run, so each such run can take up to two days of the oldest fifteen-minute and hourly history, and runs ahead one after another add up. Minutes are cut from store time itself, outside that limit: those older than 48 hours, never past the last downsampled day. Their detail goes; the coarse tiers hold it.
2. **Behind, landing in a stretch the store has no history for.** Store time moves back into the stretch, and the day it lands in is downsampled again once that day ends. The fifteen-minute and hourly buckets that hold the moment it landed on are rebuilt from the minutes stored then: what minutes from before that moment had put in them is lost if those minutes are gone by then. Once store time reaches stored rows, minutes and the buckets made from them are replaced by the newer readings.
3. **Either way.** Readings taken under that clock keep their wrong stamps. They are never re-stamped by guesswork.

| Test | Checks |
|---|---|
| `ClockJumpTests`: a year ahead for 25 hours, then set right, in one run | Every fifteen-minute and hourly row from before is still there and unchanged; minutes are gone only where ordinary retention deletes them; nothing is stamped ahead; the 25 hours are recorded at their true time; a week later downsampling and retention have caught up and the size fits the budget |
| A year behind for 25 hours, then set right, in one run | The same |
| Set back three hours, not set right | The same, read through the moved range |
| A start a month behind, inside the history, for three hours, then a start with the right clock | Store time carries on from the last store time; nothing is overwritten; nothing stalls; the time is right afterwards |
| A start a year ahead for 25 hours, then a start with the right clock | That run's readings are stamped ahead; no fifteen-minute or hourly row that ordinary retention keeps was deleted or changed; earlier history reads at its right times; the jobs run; the size fits the budget |
| A start with the wall clock two hours behind | Store time carries on from the last store time; no minute is overwritten |
| A start a year ahead, set right after five minutes | The correction is followed; nothing was written while the clock was wrong |
| `ClockStartTests`: a restart ten days later, at a longer uptime than the last pull's, with the clock right | Store time is the wall clock; earlier history reads at its true times |
| A relaunch with the clock right | Store time takes it; the readings of the first quarter hour are taken afterwards |
| A relaunch after the clock was set a year ahead and not corrected | Store time takes it from then (cost 1) |
| A relaunch after the clock was set three days back | Store time carries on from the last store time; nothing is overwritten |
| A day of buckets made a year ahead, then the real readings of that day a year later | The buckets hold the real readings |
| `SkewedReadTests`: a skew of 11,843.4 seconds, at each resolution | Buckets stay on whole minutes, quarters and hours, a whole number of buckets from where they were; the history's recorded-through time equals `recordedThrough()`, on a whole minute |
| A jump a year ahead with a reading not yet taken | The dropped stretch reads as unknown at every resolution |
| `ClockGuardTests`: the clock pushed a minute off before every pull, half a minute apart, both ways | Store time never goes back and absorbs at most a minute an hour |
| A start 50 s ahead, corrected five minutes in; corrections of 1, 30 and 50 seconds | Inside the window each is followed, back only onto clear history |
| `ClockWalkTests`: the clock walked 30 or 50 seconds, forward or back, at eight pulls in a row, with a sampler that stamps and keeps readings as the real one does | No minute written before is rewritten; every minute holds only readings from within a few seconds of it; recording carries on |
| `StoreTimeCorrectionTests`: made-up afternoons with a clock that is wrong by a minute to a year, forward or back, and is corrected once or twice in the first minutes, with crashes and quits meanwhile | Every flow table, the roll-ups included, ends as the same afternoon with a right clock leaves it |
| `StoreTimeMoveTests`: moves of any part of such an afternoon by any number of seconds | No rule of the tables refuses one; there and back leaves everything as it was; each connection that moves takes a new revision, in the order it had |
| `StoreTimeStartTests`: starts after a settled run, after one or several that never settled, and after one cut off just after a correction | Store time never goes back onto a settled run; short runs ahead give way after ten minutes, in their order; nothing is owed after a crash |
| `StoreTimeMeetingTests`: a clock set to just before an earlier run and then right; a start that comes to where a run stands that was stored ahead; runs that were counted, that lie half in what moves, that gave way to a clock that was wrong; and what a crash left past how far its run was read, with a clock that says a moment between the two at the next start, or after it | What is settled or counted stays, is counted once, and the next start is right; a run moves whole or not at all; what gave way comes back to where it stood |
| The same: a start days behind, set forward to the middle of a run that never settled; and pulls that go on while the pipeline has not opened | The run stays whole; no correction is followed before what the last start left is ended, and one that comes in time is followed then |
| `StoreTimeOpeningTests`: a start whose database takes four minutes to open, and one of four seconds; the slow one then set right by half an hour, forward and back | Two gaps, "not running" up to when Sight started and "not looking" from there to its first look, or the first alone; both move with the correction |
| `StoreTimeSightingsTests`: a start eight days behind for two minutes, one that is set forward onto an earlier run, and one that is put back before one; a short run that passes one as it gives way; an agent's session that was heard of before it connected | Everything both saw is first seen when the earlier of the two saw it, and that session when it first connected |
| `StoreTimeLivesTests`: starts one after another, short and long, with clocks wrong by seconds to weeks and set again meanwhile, half of the time in some of them to just before an earlier run, or, after a crash with a connection held, to some moment of the last seconds before it, from seeds | What is settled never moves, and is counted once; no connection stands outside its run, or before its first sighting; the run that is going on stands where store time says; the store refuses nothing |
| `StoreTimeKeeperTests`: a correction that cannot be written; both erases before one; a pipeline that begins again after one; two in a row; one whose pull waits | The saved clock, the rows and what the pipeline is told change together or not at all; the pipeline's time never goes back; no job runs too early; the minutes of coverage follow each other; what is seen up to a minute after the pull read the clock moves, and what is seen later does not |

## 8. Durability and what a crash loses

One commit a minute, with `synchronous=FULL`. **After the app crashes, is killed or quits, at most two minutes of readings are lost**: the minute in progress and the one waiting for its commit, which a `notRunning` gap then covers. **Except in the first fifteen minutes after a start**, when the store writes no readings yet (§7): then everything since the start is lost, and a run shorter than fifteen minutes stores nothing. A commit, seal, downsample or retention cut off part-way leaves nothing of itself: SQLite ignores WAL frames after the last whole commit.

**Power loss and kernel panics.** A commit is synced with `fsync`, which on macOS reaches the drive but may wait in its cache (`fullfsync` is off for commits). A checkpoint, which copies the WAL into the database file, flushes the drive's cache (`checkpoint_fullfsync` is on, as the system SQLite already has it; both are set explicitly). So a power loss or a kernel panic can lose the commits since the last checkpoint that the drive had not yet written out. A checkpoint comes every 1,000 pages of WAL: about every hour at 250 series, and every several hours on a Mac with few series. The database is left whole either way: SQLite's WAL checksums stop at the last complete commit. This is not tested; no test can cut the power.

Tested by:

- `CrashTests`: a writer process (`SightStoreCrashWriter`, test only) is killed with SIGKILL at random moments over four rounds on one database. After each, the database passes `integrity_check` and `foreign_key_check`, no minute is in both minute tables, everything the writer reported as committed is there, and nothing is there past the time the writer announced for the pull in progress, which it prints just before that pull. The writer writes each line straight to the pipe, so the check assumes nothing about how fast the writer runs or where a kill lands. The last round runs until the writer has committed past its first downsampling, so at least one kill comes after the jobs have run. Each kill comes a random delay after the writer's first report in the round (in the last round, after the report past its first downsampling). The delays come from a seeded generator; the seed is printed on failure, and `SIGHT_CRASH_SEED` repeats the delays, though not exactly where in the writer's work each kill lands.
- `FlowRetentionCrashTests`: the same process, made to do the flow store's jobs day after day (§15.11), is killed six times on one database. After each kill the database passes both checks and every day the process reported as done is done; at the end it holds what a database whose jobs were never cut off holds. The seed is printed and repeated in the same way.
- Copies of a database whose WAL is cut at several points inside one pull's transaction, a seal, a day's downsampling and a retention run. Each copy opens whole, either before the cut transaction or after it: a day is downsampled entirely or not at all, and retention has deleted everything due or nothing.

Closing the database does not copy the WAL into the main file; the next open replays it. Nothing is lost either way.

## 9. What the store takes from the sampler

The store uses two things M1-20 added to the sampler framework for it:

1. **Gaps cover the slots they stand for**, from the start of the first slot without a reading to the start of the slot after the last, so a gap is never of zero length. The store keeps gaps exactly as the sampler gives them.
2. **`VitalsProvider.metrics(of:)`** lists the metrics of a source that have points in the last hour, so a metric that appeared and went away between two pulls, an interface up for less than a minute, is still stored.

It also relies on how the sampler already behaves:

- **The rings keep at least ten minutes**, and keep their points in time order: a reading stamped at or before the newest drops the newer ones, as when the clock is set back. The store's handling of a jump depends on that order (§7).
- **A change of a source's capabilities** (M1-20 part b, a source asking to be asked again) leaves the source listed in `capabilities()`, unavailable or not, and leaves its metrics and their points and gaps in the sampler's hour. So the store reads the same points and gaps through such a change (`CapabilityChangeTests`). The one thing it takes from the table is the rule's slowest interval, to judge whether two reads followed each other. It judges with the rule in force at the pull, so when a rule gets shorter between two reads, the minutes between them read as unknown, though no read was due. The store errs toward unknown here, never toward a quiet minute that missed a read.

It does not depend on a read deadline (there is none yet; M1-17).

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

These figures were measured before store time (§7) replaced the earlier clock guard. Store time changes which time rows are stamped with, not how many rows there are or how they are read; the CI-scale check below runs on the current code.

Every read is one key range per series, so the times depend on the rows of that series, not on how many series there are, except the scan of the recent table, which holds at most six hours of every series.

**Bytes written, against the plan.** The plan estimated about 90 MB a day of WAL. That counted only what the per-minute commits and the seals append to the WAL. The measured 414 MB also counts the checkpoints that copy each page into the main file. The review measured 262 MB a day on a database three days old: 69 MB from the pulls and about 37 MB a seal; about 132 MB of the total was WAL frames and the rest checkpoints copying pages. Sealing dominates because it rewrites six hours of minutes into the series-ordered table. Sorting them in memory saves about 12% of that (32.4 MB a seal before, 28.7 MB after); a larger page cache made no difference. Per year, 414 MB a day is about 150 GB for 250 series on a Mac that is never off. Measuring it on a real laptop, and a larger autocheckpoint, belong to M1-17.

**Every CI run**: a year of 25 series, the fifteen-minute and hourly history written directly in the order downsampling writes it and four days through the real pipeline, must fit 8 MiB (the WAL's cap, which does not grow with the number of series) plus a tenth of the rest of the budget: 29.5 MB against 37.5 MB, in about 3 seconds. Nothing is timed (M0-26): a shared CI runner can be many times slower than a laptop, with other tests running beside this one. Instead, the statements that `MetricsStore.history(of:in:resolution:)` itself runs for one series are noted as they run, for the four ranges a chart draws and for a year in hours, and each is checked by SQLite's own plan of it (`EXPLAIN QUERY PLAN`): there are the statements expected and no other, each table is searched by its key, and none is scanned whole. The recent table's key begins with the time, so its search gives every series' rows, at most six hours of them. A lost key, or one statement more, fails there on every run; a statement given a wider range than it needs has the same plan, and does not. The times, and the ticket's 50 ms, belong to the full run (`SIGHT_MEASURE=store`), whose figures are above.

**Per series and on a typical laptop.** A series kept for a year at the default retention holds 2,880 minute rows, 2,976 fifteen-minute rows and 8,760 hourly rows. Measured, a row costs about 54 bytes on disk and a series about **0.89 MB a year** in the main file (0.79 MB in its tables, the rest free pages that the next day's rows reuse). On a typical laptop, 130 series awake ten hours a day, a series keeps about 1,200 minute, 1,240 fifteen-minute and 3,650 hourly rows, about 0.33 MB a year: **about 45 MB** of tables, plus free pages and a WAL of up to about 16 MB. Bytes written scale the same way, to roughly 90 MB a day. These two laptop figures are worked out from the measurements, not measured.

## 11. Opening, migrations and the file

- **Permissions.** The folder is created for its owner only (0700). The file is created with mode 0600 before SQLite opens it, so SQLite gives its WAL and shared-memory files the same mode. A file that already existed is narrowed to 0600 after it passes its checks. Tested on all three files.
- **A file that cannot be used.** Before the database is opened, a copy of it and of its WAL is checked, so nothing of the real file changes, not even SQLite's shared-memory index of it, which even a read-only connection rewrites. The copy is made in a folder of its own beside the database, named for it (`Sight check copy` beside `Sight.sqlite`), so it is never taken for the database. On APFS the copy is a clone that shares the file's blocks, so it costs neither time nor space. On a volume without clones it is a full copy, which takes as much free space as the database while the check runs. The folder is removed afterwards; if the app dies during the check it is left behind, and the next open removes it before checking. The check is SQLite's `quick_check`, and whether the file has migrations this version does not know (a newer version wrote it). A file that fails either, or is not a database, or cannot be opened, gives a typed `StoreError`, and the database, its WAL and its shared memory are left exactly as they were, byte for byte. The store never deletes or replaces a database on its own: later tables in the same file will hold things a person cannot get back. Only an uninstall deletes the files, when the person chose that (§18).
- **A compaction still owed** for something that was cleared before a crash or a forced quit runs after the migrations and before anything else has the database (§15.8). So does the clean-up after an answer that was taken back or erased, if it is still owed (§16). Neither keeps the database from opening when it cannot run.
- **Opening is asynchronous** and runs away from the caller's actor (`@concurrent`), never on the main one, because the check reads the whole file. At full size (250 series for a year, written directly in the order the jobs write it: 188 MB) opening took 1.27 s with a warm file cache. That is too long to keep at every launch. Proposed, and not built: open at once and run the check in the background before the store's first write; the intake waits for it, losing nothing because the sampler keeps an hour, so a damaged file is still never written to.
- **Migrations** use GRDB's `DatabaseMigrator`. Each is named and its SQL is fixed text in `StoreSQL`. A released migration is never edited; a change is a new migration at the end of `StoreMigrations.identifiers`, with sample rows for it in `MigrationTests.sampleRows` and a new schema snapshot. The database is never erased because its schema changed. The list today: `metrics-1` (§3), then `flows-1` (§15), then `answers-1` (§16), then `flows-2` (§15.4). `EraseCoverageTests` fails when a migration adds a table that no erase empties. By default the migrator checks every reference in the file before it commits a migration, so one old row that names nothing would keep the whole file from opening. A migration that only adds tables holds its own references as it runs instead (`foreignKeyChecks: .immediate`), as `answers-1` does, and so does one that only adds columns which name no row, as `flows-2`; the old row stays as it was.
- **Tests:** an empty database brought to the latest version (integrity, foreign keys, the pragmas); a database at each earlier version, with that version's sample rows, migrated to the latest with every row kept unchanged, value for value; a database migrated from `metrics-1` and a new one ending at the same schema; the schema after each migration compared with its own committed snapshot (`Tests/SightStoreTests/Fixtures/schema-after-<migration>.sql`), so editing a released migration fails even once later ones exist; a newer, a damaged and a non-database file each refused and left untouched, the newer one also with a live WAL, all three of its files compared byte for byte. From the first public release on, a fixture database made by each released version is committed and migrated in tests.

## 12. Observed text and SQL

- A series is keyed by name and instance. Interface, volume and UPS names come from `MetricInstance.named(ObservedString)` and are stored only as a bound argument in `instance_text`, with the truncation mark. They never appear in SQL text, file names or public log arguments; logs carry numbers only.
- Every statement is fixed text with `?` placeholders in `StoreSQL` (files named `StoreSQL*.swift`), and values travel only as bound arguments. `Scripts/check-sql.swift`, a step of `Scripts/check`, allows only what is known to be safe in `Packages/SightStore/Sources`:
  - every `sql` argument is exactly one `StoreSQL` constant followed by `,` or `)`, whatever the spacing or line breaks;
  - the `StoreSQL` files hold only comments, `static let` string constants with no interpolation, and triple-quoted blocks with no interpolation whose closing quotes stand alone on their line;
  - GRDB's ways of building SQL from Swift values are refused: SQL interpolation (`literal:`, `SQL(`, `SQLRequest`, `SQLLiteral`, `SQLInterpolation`), the query builder (`Table(`, `Column(`, `QueryInterfaceRequest`, `SQLExpression`) and the record protocols; so is any `sqlite3_` call;
  - outside the `StoreSQL` files, `StoreSQL` may be named only to use its members: it may not be declared or extended, nor used as a local name, parameter or argument label that would stand in for it.

  The store uses only fixed SQL.

  Comments and string text are blanked before checking. It first runs on two fixture files of deliberate mistakes, every bypass the review found among them, and fails unless it reports exactly those.

  What it does not cover: GRDB's helpers that take a table or column name rather than SQL, such as `drop(table:)` and `tableExists(_:)`, are not reported. The store calls none of them today; any added later must be passed fixed text, never a stored or observed name.
- Names are never rebuilt from stored text (`../decisions.md` #28 (d)). `metrics(named:)` takes a name constant from the caller and returns the instances stored with it; a truncated instance name keeps its mark.
- Tests store made-up instance names with quotes, a semicolon and SQL keywords, a right-to-left override, an emoji, and more than 4 KiB of text, and read them back unchanged.

## 13. GRDB

| | |
|---|---|
| Package | GRDB.swift, `https://github.com/groue/GRDB.swift.git` |
| Version | 7.12.1 |
| Commit | `ba709ef3c4976c5bde0eea7e997d6a7e31ac1c8d` (tag `v7.12.1`), pinned as below |
| Released | November 30, 2026 (its changelog and the GitHub release) |
| License | MIT, copyright Gwendal Roué; its notice is in `NOTICE` |
| SQLite | The system's. GRDB's `GRDBSQLite` target is a system library (`link "sqlite3"`, `#include <sqlite3.h>`); the SQLite shipped with macOS 27.2 is 3.54.0, and with macOS 26.6.2 it is 3.51.0 |
| Its dependencies | None. Its manifest adds `swift-docc-plugin` only when the environment sets `SPI_BUILDER=1`, for the Swift Package Index's documentation builds; our builds never set it, and `Package.resolved` pins GRDB alone |

GRDB is used only for connections, the WAL pool, transactions, prepared statements and the migrator. No query builder, no records, no SQL interpolation (§12).

**The pin is the commit, not the version.** A version is a tag, and a tag can be moved. SwiftPM, building a package by itself, holds a tag to the commit recorded in that package's `Package.resolved`. Xcode, building the app, does not: with `exact: "7.12.1"` in the manifest and another commit in the committed record, it checked out what the tag pointed at and wrote that over the record (tried on December 24, 2026, with Xcode 27.3). So `Packages/SightStore/Package.swift` names the commit (`revision:`), which holds for both, and both then write the same record. XcodeGen can also pin the commit in `project.yml`, but then Xcode rewrites `Package.resolved` on every build of the app.

**Our scripts have Xcode go by the record.** Each that builds the project passes `-onlyUsePackageVersionsFromResolvedFile`, and `Scripts/test-check-app-tests` holds the shell scripts to it. Tried on December 25, 2026, with Xcode 27.3, and with git held to local copies:

- Where SwiftPM's cache on the Mac holds the pinned commit, it is taken from there and nobody is asked whether there is a newer one. Without the option, Xcode asks GRDB's address in every folder without a build, and in one whose build is from before the pin was last changed.
- Where the cache is empty, or holds GRDB without that commit, Xcode fetches it.
- Where the record names another commit than the manifest, the build stops and names the file, instead of writing over it.

`-skipPackageUpdates` does not do the same. It asks nobody either, but it does not fetch a commit that a cache with an older GRDB lacks, so the first build after a change of the pin would fail. A plain `xcodebuild`, or a build from Xcode's own window, has neither.

**One thing is still asked for in a folder without a build:** GRDB's repository has another one inside it, `SQLiteCustom/src`, for builds with an SQLite of their own. Nothing of ours compiles it, but SwiftPM fetches it with every new checkout and its cache does not hold it. With `GIT_ALLOW_PROTOCOL=file` in the environment, `Scripts/check-app-tests` and `Scripts/build-app` leave it out, and git asks nobody. `Scripts/check-app-packages` refuses such a checkout as not whole, so delete `.build/DerivedData/SourcePackages` before `Scripts/check` runs in that folder. The bar is git's alone: SwiftPM downloads the update library's archive by itself where its cache does not hold it.

Two checks hold it, both run by `Scripts/check`:

- `Scripts/check-imports.swift` refuses a manifest or a committed `Package.resolved` that names anything but the commit above.
- `Scripts/check-app-packages` looks at what the app was built from: the packages Xcode resolved are the ones the committed records pin, all of them and no other, and the sources it compiled are at those commits, unchanged. It covers the packages fetched from a repository, which today is GRDB alone, and not built code that a manifest of ours names by its SHA-256.

To move to another release: read what changed since, put the new commit in `Packages/SightStore/Package.swift` and in `Scripts/check-imports.swift`, run `swift package --package-path Packages/SightStore resolve`, and commit the new `Package.resolved` with this table and the version in `NOTICE`.

## 14. Limits and assumptions

- History is written once a minute, so a crash, a kill or a quit of the app loses up to two minutes, and a power loss up to the last checkpoint (§8). In the first fifteen minutes after each start no readings are written: a crash, a kill or a quit then loses everything since the start, and a run shorter than fifteen minutes stores nothing (§7). A reading whose read finishes more than about 70 seconds after its minute ends stays in the sampler's hour only (§5).
- A clock wrong when the app starts, and not corrected within fifteen minutes, has the three costs in §7, until a start with the right clock is taken. A jump of the clock while the app runs drops the readings since the last minute taken, about 70 seconds, and reads can place a value up to half a bucket from its true time while the clocks disagree (§7).
- **Verify** on the test Mac: setting the wall clock by hand does not move `CLOCK_MONOTONIC_RAW` (§7).
- A sleep longer than the sampler's hour is stored as `fellBehind`, the word the sampler uses for skipped slots. No `GapReason` says the Mac was asleep; that question is in the backlog.
- Opening checks the whole file: 1.27 s at full size (§11). The app opens it off the main actor and the meter shows without waiting for it, so this does not hold the launch; how long launch takes with a full file is M1-17's to measure.
- Erasing cannot reach blocks an SSD keeps after they are freed (§6).
- The size figures assume 250 series always awake; a real Mac with dozens of temperature sensors (M1-07, not built) scales them by the per-series figure.
- The store does not judge a counter's increase per bucket; a reader works it out from `last` (§4).

## 15. Flows

Migration `flows-1` (M2-07, its schema piece) adds the tables of connections to the same file, after `metrics-1`. `FlowStore` writes and reads them (§15.7, §15.8), keeps the roll-ups (§15.10), deletes what is past its time and erases everything when asked (§15.11), and the flow pipeline calls it (§15.9); nothing in the app starts the pipeline or calls the jobs yet. Its SQL is in `StoreSQL+FlowsSchema.swift`; `schema-after-flows-1.sql` pins it. Migration `flows-2` (M2-30) adds to `session` the program the session was recognized by; its SQL is in `StoreSQL+SessionPrograms.swift`, and `schema-after-flows-2.sql` pins it. Every table is `STRICT`: a column holds only its declared type, so text, a blob or a fraction can never stand where a number, an identifier or a count belongs. The enumerations' codes are `SightFlows`' as of its commit `0b92ea65` (`FlowCoded`, `NameSource`, `DestinationClass` and the types beside them); the tables below list them.

### 15.1 Tables

All times are Unix seconds in store time, REAL, except `session.root_start`, `process.start` and `process.parent_start`: when a process started, as the system reports it, in whole microseconds since 1970, INTEGER (`ProcessKey`). `minute` and `hour` are the Unix seconds of a whole minute or hour, INTEGER; hours are UTC hours, as in the metrics store, and there are no quarter hours.

| Table | Key | Holds |
|---|---|---|
| `flow_run` | `id` | One provider run as the pipeline saw it: source, start, how far it was read (`read_through`), the provider's latest completed look (`latest_look`, NULL before the first look and for a provider with exact times), its end (`ended`: the last moment stored under it, which after a crash can be some seconds past how far it was read), store time less stream time, and the provider's coverage table as it stood, from which a reader rebuilds `ConnectionCoverage` |
| `actor` | `id`; unique `uuid` (the `ActorID`) and (key kind, key, cut mark) | One row per actor key, with its kind and the name it reads by when no registry entry names it: an actor of any kind may lack one, and macOS and an actor nothing is known about never have one. The kind is the observed one, which `kind_fits_key` holds to the key; what the person says a program is (M2-28) is not here but in a table of its own, by the program's signature (§16) |
| `session` | `id`; unique `uuid` (the `SessionID`, minted by the store) and the root (pid, start, agent key, rule) | The session history the engine does not keep: actor, kind, outer session, whether its chain is complete, the project (identifier and path, no project, or not known), the host app's name (a name, no host, or not known), first sighting, end, and the program it was recognized by (`root_…`, `flows-2`): where that is and who signed it, each as `process` has it |
| `process` | `id`; unique (pid, start) | Only processes a stored connection names: path, name, signature, parent, whose account it is (never its number), the actor and session at first reference, exit. Never arguments, environment or working directory |
| `destination` | `id`; unique `key` | The evidence key, one kind byte and a payload, and when this Mac first and last contacted it (NET-4). Naming it is done when it is read |
| `contact` | (actor, destination), `WITHOUT ROWID` | When an actor first and last contacted a destination: first contact for the actor, and M3's "already reached" |
| `flow` | `id` | One row per connection, updated in place: run, process, actor, session, how the attribution was made and joined, tool, transport, both ends, direction, host name, destination, bytes, first and last sighting, whether the provider's looks still see it (`sighted`), end, first contact, and the revision (`rev`) a reader's cursor follows |
| `flow_gap` | (source, stream, start, reason), `WITHOUT ROWID` | Each source's gaps on its connection and process streams, in the six `GapReason`s: those the provider sends, and the three the store writes itself (`notRunning` and `notLooking` at a start, `subscriberFellBehind` at a resync). Codes up to 15 leave room |
| `flow_coverage` | (run, minute), `WITHOUT ROWID` | Each minute the pipeline was reading a run: the longest interval in force in it, what the provider was doing, and the latest and highest counts of processes it could not read and records over the limit. A minute with no row was not observed |
| `flow_minute` | unique (minute, source, actor, session, destination), NULL session and NULL destination each one key | Connections first seen in the minute, how many started exactly, how many have ended, and bytes where known |
| `flow_hour` | unique (hour, source, actor, session, class, service key) | The same by destination class: 0 unrecognized, 1 this Mac, 2 a service (with its key), 3 not kept, 4 not known. Never a host or an address |
| `flow_progress` | one row | The next revision, how far roll-ups have reached, retention's place and reference, where first-contact history begins, the last erase |

Indexes on `flow`: `first_seen`; `rev` (unique); `connection` where `end_time IS NULL` (unique: one open row per connection, as the provider never reuses an identifier); (actor, first_seen); (session, first_seen) where `session IS NOT NULL`; (destination, first_seen); `process` where `process IS NOT NULL`. On `flow_minute`, `destination` where it is not NULL, and on `contact`, `destination`: with these, deleting a process or a destination, and asking whether anything still names one, seeks instead of reading `flow`, `flow_minute` or `contact` whole, which a test reads from SQLite's own program. The roll-ups' keys are unique indexes on `ifnull(session, -1)` and `ifnull(destination, -1)` (and `ifnull(service_key, '')`), so no session, no destination known, or no service each count as one key; an upsert may name the expression as its target.

### 15.2 Unknowns, and what "not kept" means

- A fact a provider may lack has its value column or columns, NULL when not known, and a reason beside it, `…_unknown`: **1** not covered, **2** not reported, **3** not kept. A CHECK holds exactly one of the two, and for a fact of several columns (an end's address and port, a signature, a parent, bytes sent and received) all of them or none. So an unknown can never be stored as a zero, an empty text or a default.
- **Not kept** means Sight had the fact and chose not to store it. It is in use for a browser's connections (the owner's ruling on M2-07, "live only"), and for those of a program that could not be told from a browser in time (§15.9), so it does not say that the program is a browser: the remote end, the local end and the host are not kept, both first-contact answers carry reason 3, and the connection names destination 1: the one row whose key is `0x04` with no payload, which the migration makes. One CHECK holds all five reasons together, both ways: a kept far end never carries reason 3 on any of them. Another holds the far end not kept and destination 1 together, both ways, so no such row can keep pointing at its address's row, and no kept far end names destination 1. On `destination`, a CHECK ties id 1 and the key `0x04` to each other; on `contact`, a CHECK refuses destination 1: there is never a contact row for what is not kept. It is also what retention writes when it clears a session's host name, or a project path that was the project's only trace, after 30 days, and where the program of a session is, after 31 (§15.11). A destination is never "not known, not kept": its reason is 1 or 2 only.
- "There is none" is a plain NULL with no reason (no end yet, no session, no outer session, no team on a signature), except where none and not known must be told apart on one fact: a session's project and host app each have a `…_none` flag, and a CHECK holds exactly one of value, none and reason.
- Observed text (paths, names, a host, a project path) is a bound argument only, beside a `…_truncated` mark when it may have been cut. No length is held by a CHECK, as in the metrics tables.
- A destination key's kind byte: `0x01` an address (4 or 16 bytes, never an IPv4-mapped one, which is kept as IPv4), `0x02` this Mac (a 2-byte port, the service's as far as that can be told), `0x03` a bound host (not written in the first tier), `0x04` not kept (no payload). An actor key's kind: 0 a registry agent key, 1 an app's bundle location, 2 a program's path, 3 macOS (no payload), 4 not known (one byte, the reason's code, 1 or 2).
- *Which port a connection inside this Mac goes by:* the far end's, and for an inbound one this end's. A provider that looks infers the direction, and takes a server's side for outbound where the server has no listener that it can see (architecture §16.9). The far end's port is then one that macOS gave the client for this one connection. So where the direction is inferred, the far port is 49152 or higher and this end's is lower, the key has this end's, as the client's side of the same connection has. 49152 is where macOS begins to give out such ports by itself, read on macOS 27.2. A person can have it begin lower, and then the server's side goes by the client's port as before.

### 15.3 Codes

| Column | Codes |
|---|---|
| `source` (runs, gaps, roll-ups) | 0 sampling, 1 the content filter, 2 demo (never written) |
| `flow_run.scope` | 0 the person's own processes, 1 every process |
| `flow_run.cov_*` | 0 exact, 1 sampled, 2 inferred, 3 unavailable |
| `flow_run.name_sources` | bits: 1 the flow, 2 DNS answers, 4 TLS ClientHello; 8 to 128 reserved, one for each host source reserved in `flow.host_source` |
| `actor.kind` | 0 app, 1 agent, 2 bot, 3 macOS, 4 possible agent, 5 program, 6 not known; each key kind names only the kinds that fit it (`ActorKind.fits`) |
| `session.kind`, `session.rule` | 0 agent, 1 bot; 0 a code signature, 1 an executable's path |
| `process.validity` and `session.root_validity`, `process.account` | 0 not checked, 1 invalid, 2 valid without Apple's anchor, 3 anchored to Apple; 0 the person's, 1 another person's login on this Mac (below) |
| `flow.strength` | 0 observed, 1 remembered, 2 incomplete, 3 none |
| `flow.join_flags` | bits: 1 provisional, 2 joined inside a process-stream gap, 4 joined after the wait ran out, 8 may have lost a session, 16 revised once |
| `flow.tool` | 0 the subject itself, 1 named by the process row's name, 2 not known (with its reason) |
| `flow.transport` | 0 TCP, 1 UDP, 2 other; 3 to 7 reserved |
| `flow.direction` | 0 outbound, 1 inbound |
| `flow.host_source` | 0 the flow, 1 a DNS answer, 2 TLS ClientHello; 3 to 7 reserved |
| `flow.sighted` | NULL for a provider with exact times; 1 while its looks still see the open connection; 0 when its holder could not be read whole |
| `flow_gap.stream`, `flow_gap.reason` | 0 connections, 1 processes; 0 not running, 1 switched off, 2 fell behind, 3 source failed, 4 subscriber fell behind, 5 not looking; 6 to 15 reserved |
| `flow_coverage.state` | 0 looking, 1 a look overdue, 2 switched off; 3 to 7 reserved |
| `flow_hour.class` | 0 unrecognized, 1 this Mac, 2 a service, 3 not kept, 4 not known; 5 to 15 reserved |

The large tables' codes leave room: `flow`, `flow_gap`, `flow_coverage` and `flow_hour` will hold millions of rows, and a CHECK can be widened only by rebuilding its table. A reserved code is accepted by the CHECK and written by nothing until a later piece defines it. So a store a later version wrote can hold one, with no migration that would keep this version from opening it. `SightFlows` refuses it as a value; what a reader then says of the row is in §15.7. A run's mask of name sources leaves the same room, so a run can list a later host source. Every other code list is exact.

Classes 5 to 15 of `flow_hour` can only be classes with no service key: `service_key_for_service` ties a key to class 2 alone. That is accepted. The hour tier is ruled never to hold a host or an address, and a service is the one named destination it may keep; every other class says what kind of destination a connection had, not which one. A later class that needed a key of its own would need the table rebuilt.

**Whose account a process belongs to** (`process.account`) is told by `AccountKind`, the one definition the product has for that ([policy-engine.md](policy-engine.md) §2). Code 1 says that the process runs under another person's login, by its user ID. Until a provider says whose login a process belongs to, that can also be a program the person started as that account (§15.12). Of a process that runs as root, or under an account macOS runs a service under, the account is not known: it may be macOS's, the person's own by `sudo`, or another person's. The reason is then "not covered" (1), or stays "not reported" (2) on a row that was written before the process's user was known. Like every fact of a process, the account is filled in once where it was not known for reason 1 or 2, and never changed after that (§15.7). Until this rule, code 1 stood for whatever was not the person's, macOS included, so nobody could be called another person by it. The meaning is fixed here before any release writes the column. That was free: no part of the app makes the store or the pipeline yet, so no file holds the older one. The columns, their CHECKs and their codes are as they were. After the first release such a change needs a migration.

### 15.4 What the database refuses, and what it cannot

Every CHECK is named, so a refusal names the rule. A test breaks each one, from each side where it has two, and fails if one has no name or no case. Besides the conventions above and the column types `STRICT` holds, they hold:
- a run read through, looked at and ended no earlier than its start;
- on `flow`: a last sighting no earlier than the first, and an end no earlier than the last sighting; the three end columns set together; an end inside a gap never exact, never with byte counts, and with their reason 1 or 2, never 3; never new for this Mac but not for the actor; a far end not kept with neither end, no host and both first-contact answers not kept, and on destination 1, which a kept far end never names; session facts exactly when there is a session; a remembered attribution only with a session; never provisional and revised at once; "may have lost a session" only without one; a tool named by its process only with a process;
- on `session`, for the program it was recognized by, what `process` holds of its own: where the program is or a reason; its signature whole or a reason; no team, and no cut mark, without the text beside it. A session from before `flows-2` says that neither was reported (2);
- counts and bytes not negative; addresses of 4 or 16 bytes, ports 0 to 65535, identifiers of 16 bytes; an address key never IPv4-mapped; session and destination ids positive, as the roll-ups' keys read a missing one as -1; destination 1 the `0x04` key and no other row that key; no `contact` naming destination 1;
- a service key of 1 to 64 bytes of `a` to `z`, `0` to `9` and `-`, kept exactly for the service class; a coverage count no higher than its minute's highest; a roll-up's exact starts and ended connections no more than its connections, and its connections with bytes known or not adding up to them, neither fewer nor more.

What a CHECK cannot hold, because it needs another row, another table or the history of a row, and the writer must (§15.7 says how):
- **Destinations and first contact.** `flow.destination` is exactly the far end's key (for a far end not kept, the CHECKs hold it). A roll-up's `class` matches its destination's kind. Retention and erasing never delete destination 1, and nothing updates its times, which stay those the migration wrote (0).
- **Who.** An actor is keyed by the registry exactly when the connection has a session, and is that session's agent; a session's `agent_key` equals its actor's key and its kind is its actor's; strength "none" exactly for an actor nothing is known about; a tool named by its process only when the process's name is known. A registry agent's stored name is replaced when the registry later gives another for the same key.
- **Whose session it is.** A connection of a session has its far end only where the session's row covers the program the connection's answer names, and the list says of the row's program that it is no browser's. A connection whose answer may have lost a session has none: the CHECK above only keeps that mark from standing beside a session. What a row says of its program changes only as §15.7 has it.
- **The run.** `sighted` is NULL exactly for a provider with exact times, and every fact stays within the run's coverage table.
- **Times.** `last_seen` on `actor`, `destination` and `contact` is the greater of the old and the new, and times are clamped when store time moves back at a start; an end inside a gap never sets `last_seen` below `first_seen`. By ruling, no CHECK holds a session's end against its first sighting or a run's end against its read-through, since store time may move back at a start; the writer clamps.
- **What an update may write.** A row's first write never has the revised bit. The remote end, the local end, the host and the destination are fixed at a row's first write: a later record that would change them is refused, and a row stored as not kept is never made kept again, whatever a later record says (§15.8). Only two things clear them, all at once and with first contact: a revision that does not keep the far end, and the browser scrub. The first-contact columns are written by those two, by a revision that names another actor, and on another connection to the same destination whose answer rested on a connection revised or cleared (§15.7, §15.8). A record that is only a later one never writes them.
- **The browser scrub** is one statement over a browser's stored rows: remote, local and host to NULL with reason 3, both first-contact answers to NULL with reason 3, and the destination re-pointed to destination 1. A test shows that this UPDATE passes every CHECK on a row that was kept, and that an UPDATE leaving the local end, the host, first contact or the destination as they were, or giving this Mac's first contact reason 2, is refused. With it, in the same transaction: the actor's `contact` rows are deleted, destination rows only it named are deleted, its `flow_minute` rows are folded into destination 1, and its `flow_hour` rows for the whole year are folded into class 3 with no service key (§15.8).
- **Gaps.** Only a `notRunning` or `subscriberFellBehind` gap ends rows inside it.
- **Revisions and progress.** `rev` stays below `next_rev`, `next_rev` never goes back, and `flow_progress` is updated, never deleted.
- **Ids.** Ids are left to SQLite; an outer session is inserted before its inner one.
- **Roll-ups and retention.** Sums saturate: two rows at `Int64.max` raise "integer overflow" in `sum()`, so the upper and the lower halves of the bytes are added apart and a total is held at `Int64.max`. A minute or an hour made again loses the rows it no longer has (§15.10). Retention deletes flows by `first_seen < cut AND end_time < cut`, so the index on `first_seen` serves.
- **Binding.** A time that is not a finite number is never bound: NaN binds as NULL, which would read as "none" in `latest_look`, `ended` and the progress row's times. Times are bound as `Double`, never as `Date`, which binds as text that `STRICT` refuses. Counts are bound as `Int64`, converted with a check, never as a raw `UInt64`: one above `Int64.max` crashes inside the database library.
- **Bytes.** Whether a key's bytes are UTF-8.

### 15.5 References, retention and erase

Every reference is declared with no action on delete or update, checked at the end of each statement: a row still named cannot be deleted. Retention and erasing therefore delete the rows that name a row first. §15.11 says what is kept for how long, how it is deleted, and what erasing does.

The references retention deletes through each day, a process's from `flow` and a destination's from `flow`, `flow_minute` and `contact`, are indexed (§15.1). `flow_coverage.run` is served by the table's primary key, (run, minute). Those with no index of their own are `flow.run`, `process.actor`, `process.session`, `session.actor`, `session.outer`, and the roll-ups' actor and session. With them SQLite would scan the child table for each parent deleted. So sessions, actors and runs are looked through once a week and all together, with SQLite's check of each row off and its check of the whole made at the end (§15.11). An index can still be added by a later migration without rebuilding a table.

### 15.6 SQLite, and what comes later

The schema uses partial indexes (SQLite 3.8.0), `WITHOUT ROWID` (3.8.2), indexes on expressions (3.9.0) and `STRICT` tables (3.37.0, the newest it needs); the store's statements use UPSERT (3.24.0). The metrics tables of `metrics-1` are not `STRICT`, and stay as released. A later migration that adds a column to a flow table with `ALTER TABLE … ADD COLUMN` must name its type, as `STRICT` requires. It can add no rule of the table's own either, so in `flows-2` a rule over several columns stands on the last of them, where SQLite holds it for the whole row. The system SQLite on macOS 27.2 is 3.54.0; a test reads the version and the features the schema uses. On macOS 26.6.2 it is 3.51.0, read there in a virtual machine on 24 December 2026, as the macOS 26 SDK's headers say. That is newer than all of these ask for. The store's tests have not been run on macOS 26. **Verify** there that it takes `flows-2` on a table with rows and keeps the same text of the table, which SQLite puts together itself when a column is added.

Later pieces of M2-07 add the size cap and the live wiring. M3-07 and M4-09 add their migrations after `flows-2`.

### 15.7 The writer and the reads

`FlowStore` is an actor over the `SightDatabase` that `MetricsStore` uses, and the only writer of the flow tables. It implements `SightFlows`' `FlowSink`: `openRun` records a run and gives back its id, `write` takes one `FlowBatch`, `scrubFarEnds(of:)` takes the list of browsers, `leftOpen()` reads what has no end, `compaction` and `compactIfOwed()` say and do what is owed to the files, and `prepareToQuit(rebuilding:)` gives up what may wait (§15.8). `runJobs(at:)` keeps the roll-ups (§15.10) and deletes what is past its time, and `eraseActivity(at:)` erases everything (§15.11). It is made with a `DestinationClassifier`, which says what kind of destination an hour's connections went to.

**A batch is one transaction, all or nothing.** It is written in this order: sessions, the connections' changes in the order given, exits, gaps, minutes of coverage, and last how far each run was read. So the read-through never says more than the rows show. Each write of a connection takes the next revision, from `flow_progress.next_rev` read inside the transaction; a batch that is refused takes none.

**Refused, failed, not open, not told the browsers.** The caller is told which:
- **Not told the browsers:** since it was opened, the store was not given the list of browsers (§15.8). It takes no run and no batch until it is, and the same write is then taken.
- **Refused:** the tables or the writer cannot hold the batch, and the same batch is refused again. That is any constraint SQLite reports (a CHECK, a unique index, a reference, a `STRICT` type) and any `FlowRefusal`, the writer's own rules below.
- **Failed:** anything else, such as a full disk or a busy file. The same batch may be written later.
- **Not open:** the store was closed.

The log has the refused rule's own name or SQLite's code, never a message, which can carry values.

**Identifiers.** The store mints a random `ActorID` for an actor's key (kind, bytes and cut mark) and a `SessionID` for a session's root the first time it meets each, and finds the row again by those columns. Keys are compared as bytes: two spellings of one path that Swift calls equal are two actors. Row ids never leave the store.

**What is remembered between batches** is four things: the browsers the store was last told of (§15.8), how old the contact history is (below), how many connections were stored without their far ends because of what their session's row says (below), and whether and why the files must be rebuilt, which the database's own mark says too (§15.8). No row or id is cached.

**What each value does:**

| Value | First time | Later |
|---|---|---|
| Actor | A row with its kind and name | The first sighting moves earlier and the last later. A registry agent's name and kind are replaced when the registry gives a name, and its sessions' kind follows. An app or a program keeps what its key first gave it |
| Session, with its facts | A row. The session it was started inside is written first, from the same batch if it is there; if the store never heard of it, it is made with only its agent known | The first sighting moves earlier. The outer session first given stays. The latest word on the chain and on the end stands, the end held at the first sighting or later. A project and a host are written only where none was known for reason 1 or 2: a known answer stays, and one the store cleared (3) stays cleared. A project known by its path is given its identifier, once. Its program is learned once (below) |
| Session, only named by a connection | A row with the connection's chain and the program its answer names; the project and the host not reported (2) | Its program is learned once (below). A connection teaches a session nothing else |
| Process | A row, with the actor and session of the connection that first named it | Each fact not known for reason 1 or 2 is filled in, on its own. Actor and session change only with a revision |
| Exit | On the process's row, never before its first sighting (moved there, it is not exact) | An exact exit replaces one that was not; nothing else does. An exit of a process no stored connection names is left out, so the caller hands it after that connection |
| Gap | A row by source, stream, start and reason | The later finish stands |
| Minute of coverage | A row by run and minute | The latest reading stands, with the longest interval that was in force in the minute and the greatest of each highest count |
| Run's progress | — | Nothing goes back. An end is never before what was read |

**The program of a session** (M2-30). A session is a browser's by the program it was recognized by (§15.9), so its row says which that is: where it is, and who signed it.
- *A row learns once.* A fact nobody had reported (2) is taken from any later word about the session, the feed's or a connection's; "not covered" (1) gives way to the fact alone. A known fact never changes, and a path the store let go of (3) is never taught again.
- *It learns only from a word about the same program:* one that knows what the row does, and says the same. A signature then never lands beside the path of another copy, nor a path beside another signature. A word that lacks what the row has could be about either, so it teaches nothing.
- *The row is asked, not the answer.* When a connection comes with its far end, the store teaches the row what the answer says, and then asks the list it was last given about the row's program. A clearing will look for the session by its row, and an answer that knows less than the row is right to keep the far end.

| The session's row | What is stored |
|---|---|
| Covers the program the answer names, and the list says of the row's that it is no browser's | The connection with its far end |
| Covers it, and the list says so neither of the row's nor of what the answer knows: a listed browser's, one that may be one's, or one that nothing is known of | Nothing. The batch is refused (`sessionFarEnd`), since the pipeline asks the same rule and hands over no such far end |
| Covers it, and has a listed browser's signature that the answer's provider can never read, so that by what the answer knows the program is no browser's (§15.9) | The connection without its far end, and it is counted: the pipeline did right by what it was told |
| Does not cover it | The connection without its far end, as a listed browser's, and it is counted |

- *A row covers a program* when every fact of it that the rule may ask for is known in the row, and is the same (`FlowRootProgram.covers(_:)`): the signature, and for an agent the person added the path too. The session of an agent the registry names is a browser's by its signature alone, so the path is not compared once that is known.
- *Why a row may not cover an answer, with nobody at fault.* Within one run of Sight the pipeline tells one program of each session. But a session keeps its row for as long as its first process runs, and Sight may stop and start meanwhile. That process may by then run another copy of the agent's program, from another place. The new run of Sight recognizes the same session by that copy, and the row has the first. `SessionTwoProgramsTests` shows it with two session engines, one after the other. The other way is the path's age: a process of a session that ended a month ago still connects, and its answer has a path that the row let go of. Were such a far end stored, no clearing would find it by the row. And a refusal would lose the counts and blame Sight.
- *It is counted* (`FlowStore.farEndsLeftOut`), since the store was made: a connection once, whether it was stored without its far end or a revision cleared it. So a screen can say why a place is missing where the session's program is no browser's. A batch that fails counts nothing.
- *A row whose program this version cannot read* vouches for nothing: its connections are stored without their far ends and counted, and nothing is written over what it says.
- *An answer that names no session and may have lost one* has no row to ask. A far end that comes with it is refused too (`lostSessionFarEnd`), as the pipeline keeps none (§15.9).

**A connection's row.** A change is one of four:
- **Opened** writes the row, its actor, session, process, destination and contact. The tables allow one open row for a connection's identifier.
- **Updated** writes the bytes, the last sighting (which never goes back), whether the looks still see it, and the end. An end before the last sighting stored is moved to it and is then not exact. Both ends and the host are compared, not written: a record that would change any of them, or whether they are kept, is refused. Everything else the first record fixed (transport, direction, process, first sighting, attribution, first contact) is left as it was, whatever the later record says.
- **Ended inside a gap** is the only change that may say so. The end is the gap's, never exact, and the bytes are dropped, with reason 1 where the run has no counts at all and 2 where it has: any other is refused. The last sighting moves to the look the change carries only on a row the looks still saw.
- **Revised** replaces who a provisional connection is from, once: the attribution, the process's own actor and session, and what the process did not know. It must be about the same process. What is stored at the connection's destination is then what it would have been had the connection been written with the final answer from the start:
  - its first contact is the final actor's, worked out against the final actor's own history: an older contact there, or a connection of its own there that was written earlier. An answer that was not known stays so;
  - the contact goes to the final actor. The first actor's contact is worked out again from the connections it still has, or deleted when it has none. One older than this connection stays, without this connection's last sighting;
  - an answer that rested on this connection's is put right: a later connection of the final actor's that was called its first there no longer is, and the first actor's next connection there is its first where this one was. So one connection is an actor's first at a destination, whatever order the revisions come in. A connection whose answer changes takes a revision of its own.

  A revision says whether the far end is kept. One that ends on a browser outside a session, or on a program that may be one, does not keep it: in the same transaction both ends, the host and first contact are cleared to reason 3, as the scrub clears them, the roll-ups that counted it at its place let go of it (§15.10), and nothing stored for anyone else tells of it (§15.8). A far end not kept is never brought back.

  A connection that has ended is revised for one purpose only, to take its far end back; a revision that keeps it is refused. Only open rows are indexed by connection, so an ended one is found among those of its process. Its answer must still be provisional.

Every record is held to its run's coverage, as the provider's own table says: its source; a value only where there is coverage, and "not covered" only where there is none; an exact time only from a provider that has them; a name only from a source the run has; and `sighted` exactly for a provider that looks. Demo mode's runs and gaps are refused.

**First contact** is worked out when a connection is opened, inside the transaction, before its own destination and contact are written: new for this Mac when the destination had no row, new for the actor when the pair had no contact. It is worked out again only after a revision, and where a far end is cleared. It is not reported (2) until contacts have been kept for 1,440 whole observed minutes: distinct minutes, since the earliest run opened, in which a provider was looking and no gap on its connection stream reached in. Counting them looks for a gap over each minute, which is slow where there are many gaps (11 to 12 seconds for 100 openings with 1,000 gaps, when every opening counted). So they are counted at most once in a batch, and a count that came out short is not taken again until as many minutes of coverage were written as it lacked, or another run was opened. Once the history is old enough it stays so until the store is made again. A far end not known gives its own reason, and one not kept gives 3. A contact's last sighting follows its connection's writes, so for an open connection only seen again it is as old as the row's.

**What is read is not the present.** A connection can reach the store about 30 seconds after Sight saw it: up to 15 seconds while its program is looked at, and up to 15 more until the next batch (§15.9). A slow store, or one that is compacting, makes it later still. A page that is read right after the pipeline was asked to write what waits (`writeWhatWaits(atMost:)`) has all that was read of the providers by then, an end above all, but for a new connection whose program is still looked at. Connections are not written in the order they were first seen either, and an earlier row can change. So a reader that follows the store goes on by revision (`changes(after:limit:)`) and never by time, and one that needs what is happening now does not read it here.

**Reads** run outside the actor, each on one snapshot, and a closed store or a failed read is an error, never an empty page:
- `changes(after:limit:)` gives each connection changed since a revision once, as it stands now, in the order of the changes, and the revision to go on from.
- `connections(_:firstSeenIn:limit:)` gives all connections, or an actor's, a session's or a destination's, first seen in a span, the latest first; `openConnections()` gives those with no end.
- `day(from:after:limit:)` gives a day in parts (below), and `frame(ofDayFrom:)` what is stored of it but its connections: its runs, each with the longest interval of its minutes in the day, its gaps, its sessions, when the earliest run began and when the history was last erased.
- `leftOpen()` is what a start needs to end what the last one left open: the runs, the connections and the sessions with no end, in one snapshot, and in the pipeline's time (§7). Of a connection it gives the identifier and the run, and reads nothing of where it goes. A session row that cannot be read is left out, and so keeps no end. `unfinishedRuns()` and `latestRun(of:)` give the runs alone. `observation(over:)` gives the runs, gaps and minutes of a span, which say when Sight was looking. `session(_:)` and `sessions(during:limit:)` read the session history.
- `minutes(in:)` and `hours(in:)` read the roll-ups, and `missingConnections(in:)` says which hours have lost connections (§15.10). `lastErased()` says when the history was last erased (§15.11).

Six of them can say where something connected: `changes`, `connections`, `openConnections`, `day`, `minutes` and `hours`. While the file may still hold where a listed browser did, they fail with `FlowReadError.clearing` (§15.8). The others are given at any time.

The reads named with a limit return no more than it. `openConnections()`, `leftOpen()`, `unfinishedRuns()`, `observation(over:)` and the reads of the roll-ups take none: their size is that of what is open, or of the span the caller asks for.

A page carries its connections' runs, because nothing is written for a connection only seen again: `FlowRunRecord.lastSeen(of:)` works out an open connection's last sighting from its run's latest look. Every value is made again by its own checked initializer. A row that holds something no type has, such as a reserved code, is counted in `unreadable` and left out, and the cursor passes it. No read but that of a day walks `flow` or `flow_coverage` whole, which a test reads from SQLite's own program, and nor does anything a revision or a scrub works out at a destination. `openConnections()` and `leftOpen()` walk the index of the open connections, which they name: left to choose, SQLite walks every connection.

**A day** (`FlowDayReads`, which `FlowStore` implements beside `FlowSink`) is what a page of today's connections is made from. It begins at a moment, midnight or an erase, and has no end. It holds the connections first seen in it, and of those first seen before, the ones that have not ended or ended in it.
- *In parts, each from one snapshot.* First every connection of the day in the order it was first seen, up to a limit a part, and the position to go on from. Then what changed since the first part was read, in the order it changed, and from there on what changes. So the first reading and the ones after it are one call, and a reader that asks until there is no more has the day as it stands.
- *Everything beside them comes from the same snapshot* (`FlowDayFrame`), with every part. So a gap, a run and how far it was read always fit the connections they come with. It also says by how much the Mac's clock is ahead of store time, which a page's times need, and which runs were opened since Sight started (§15.12). None of it says where anything connected, so it is also given alone, while a clearing is owed.
- *What can come twice.* A connection that changed after the first part was read, and was read after that, comes again at the end, as it stands. Its revision says that nothing is new.
- *What comes though it is not of the day.* All that changed does. A correction of store time (§7) can take a connection out of the day that was read as one of it, and it takes a new revision.
- *What does not come: that something was erased.* After an erase the next part goes on with what is new, and only the last erase in its `FlowDayFrame` is another one. So a reader that sees that change drops every part it has and begins the day again. Else it would go on showing what the person erased.
- *The first part of a day reads every connection that is stored from before it,* since no index has when a connection ended. The parts after it do not. With 1.1 million connections stored, a month of 37,000 a day, that search took 0.13 s of processor time (release build), and the whole day in 19 parts of 2,000 took 0.9 s. An index would take some tens of megabytes there, by estimate, and one more write with each end, so there is none.

**A code this version does not know**, from a later version or a damaged row, never makes a read fail. In the tables that say when Sight was looking, the row is read so that no more is said to have been observed than is known. Demo mode's source, whose code the tables accept and the store never writes, counts as one that is not known:

| The code | What is read | Counted in |
|---|---|---|
| A gap's reason | The gap, with a reason that is not known. Something may have been missed inside it, as inside any gap, so a count over it is the least there was | `unrecognized` |
| A gap's source or stream | The gap, once for each provider or each stream it could be of | `unrecognized` |
| A run's sources of host names | The run, with the sources that are known | `unrecognized` |
| Any other code or flag of a run | Nothing: the run is left out with its minutes, which then read as not observed | `unreadable` |
| A minute's state, or the reason one of its counts is not known | Nothing: the minute was not observed | `unreadable` |

A gap is kept because leaving it out would say that Sight was looking; a run and a minute are left out because they are what says so. A gap whose times make no sense is still left out and counted in `unreadable`, since nothing says where it was. The numbers are in `FlowObservation`, and a read that finds such rows logs them as numbers. Nothing new is written under a run that holds such a code: no connection, no later record of one, no minute and no progress. A run with a later source of names can be ended, and so can the connections left open in it, or what a later version left open would stay open for good once an older one is used again: no end rests on where a name came from. A run that cannot be read at all is not ended, and nor are its connections. What a reader does with one in `flow`, `session`, `process` and `actor` is as said above: the connection or the session is counted and left out.

**Times.** A `Date` counts from 2001 and the store from 1970, so a time read back may differ from the one written in its last bits, by less than a microsecond, and is then stable. Comparing a stored time with one in memory must allow for that.

### 15.8 The browsers: the list, the scrub and the compaction

**The list.** `scrubFarEnds(of:)` takes every browser there is, not only a new one. It is called at each start, before anything is written, and whenever the list changes. The store then refuses a far end of a listed app or program outside a session, whether a connection is opened with it or a revision would keep it, and one in a session by what the session's row says of its program (§15.7). Who is a browser is the pipeline's to say (§15.9); the refusal makes a slip there a change that is lost and not a stored destination. The store does not remember the list when Sight quits, so after it is opened it takes no run and no batch until it is given one, an empty one included. A list stands even if the scrub that came with it failed: the scrub is asked for again, and until one has succeeded nothing is written and nothing stored says where anything connected (below).

**Who is known as a browser, and who is not.** The list names a browser by where its bundle is and, for those whose signature was read, by that signature. So Sight knows a browser by its verified signature and, while a signature cannot be checked, by where its program is. Two are not known:
- A copy of a listed browser under another name, while its signature is not read or is not on the list. Its far ends are stored. Once the signature shows whose it is they are cleared, as far as §15.9 says.
- A browser that is not on the list at all. It is stored like any other app until the list has it.

The pipeline counts the connections it stored on the weaker evidence, a program's place alone, apart from the others.

**The scrub.** For every app or program that is one of the listed bundles or lies inside one, in one transaction for them all, it:
1. clears both ends, the host and the first contact of every connection of the actor, to reason 3, and names destination 1, all of a connection in one statement (§15.4). Each connection takes a revision of its own, so a reader that goes on from its cursor meets it again. A statement clears 500 connections, or all of one moment where those are more: SQLite holds in memory what a statement changes until it is done. The minutes and the hours are gone through in such parts too;
2. deletes the actor's contacts, those older than its connections included;
3. folds its minutes, for each minute, source and session, into one row of destination 1, and its hours into one row of class 3. The rows are added up as they stand and not made again from the connections, since the connections behind an old minute or hour may be gone. A sum of bytes is held at the greatest number the column holds. A connection that was revised to the browser since the roll-ups were last made may still be counted for the actor it had before; its minute and its hour are made again (§15.10);
4. deletes each destination nothing names any more, and takes the times of one that others still name from their contacts and connections, or from their minutes when neither is left;
5. works out this Mac's first contact again at each place the browser had reached first. The earliest connection still stored there becomes the first, unless a contact left there is older. It is then its actor's first there too, and another of that actor's that was called so no longer is. Without this, another app's row would go on saying that something had been there before it.

Times, counts, bytes, the process, the actor and the attribution stay. A second run changes nothing, and an app the store never met has nothing to clear. An agent's session is the agent's activity, a browser it ran included, and is not cleared, unless the session is itself a browser's (Clearing by session, below). macOS and an actor not known are no browsers, so the scrub passes over them; what a browser's program did for macOS is cleared by program.

**Clearing by program.** A browser's program can connect for another actor: a helper outside the browser's bundle connects for macOS, and a renamed copy under its own path. So with each scrub the store also asks the pipeline's rule (§15.9) about every program it has seen, by where it is and who signed it. It clears the connections, outside any session, of those whose far ends that rule would not keep today. That includes a program that only may be a listed browser's.
- *One thing is added to the rule.* A process whose signature was not read counts as a browser's when another at the same path was read as one. So a copy that was read once is known on every other day too. A process whose signature was read and says something else is left alone, and so is an unread one at any other path. Paths are compared by their bytes.
- *When.* At each start and whenever the list changes, with the scrub, and once in a UTC day before anything else the jobs do (§15.11), for what was learned since. While a list is still to be cleared by, or none was given, the jobs pass over it: the scrub looks for the same.
- *The search holds nobody up.* It goes through the stored processes in a snapshot, while the writer is free, and reads a connection only for a process at a browser's path. When it finds nothing, nothing is written and no compaction is owed.
- *The clearing is one transaction of its own,* after the scrub's, which looks again and clears all there is. What the search found is only that there is something, so a connection stored in between is not missed. And no actor is ever left half cleared: the day's deletions, a new list or a crash could otherwise meet contacts and hours of which a part still rests on what is gone. It is rare: once a program is cleared, only what was stored of it since is left to clear.
- *An actor with other programs too keeps what those show.* Its contacts are made again from the connections it still has, and its first contacts and this Mac's are worked out again. Its minutes and hours stop saying where, as in step 3, if a cleared connection was first seen in them, or if they count more connections than the actor still has. The next run of the job makes those again whose connections are all still stored (§15.10).

**Clearing by session** (M2-30). A session of an agent or a bot is a browser's by the program it was recognized by (§15.9), which is on its row (§15.7). So with each scrub, and with each day's search, the store also asks the pipeline's rule about the program of every session it has. Where the rule would not let the session's far ends be kept, what is stored of where it connected is cleared, whatever program of the session made the connection. That holds for a listed browser, for a program that may be one's, and for one of which nothing is known.
- *One doubt is left alone:* that of a session whose program's place the store itself let go of by its age (`pathGoneByAge`). Every honest agent's sessions come to that, and what was stored of them was asked about for as long as the place was there.
- *Every session is asked about each time,* and not only those a new entry of the list touches: what a row knows of its program can change while the list stays (§15.9). An empty list has something to clear too: a session of whose program nothing is known.
- *When, and in what transaction,* is as for programs: a search in a snapshot, and one transaction of its own, after theirs, for all the sessions there are. It takes a place that two of them share away once.
- *What the search costs.* It reads every session's program, and nothing else where none is to be cleared: up to 0.2 seconds for the year of 80,000 sessions and for that of 320,000 (below). While the list has a session's program, each search goes through all minutes and hours too, since no index has them by session, and finds that nothing is left: 0.3 seconds of the processor's time with 1.1 GB and 1.2 with 4.5 GB, and by the clock of a busy Mac up to 4.2 seconds. The writer is free meanwhile.
- *The rest of the agent's activity is not touched.* A connection, a minute and an hour each count for one session, so only the session's own rows change: its connections as in step 1, and its minutes and hours as in step 3. A session around it, or inside it, is judged by its own program.
- *A contact is the agent's,* whichever of its sessions made it, and it goes on for as long as the agent comes back. So it can be far older than any connection still stored, and nothing says which session it was. A contact is made again from the stored connections, as for programs, only where the cleared session can have made it or kept it alive. The session can have begun a connection from the earliest of these on: its first sighting, the first sighting of its earliest connection that is cleared, and the start of its earliest hour. It can have until the latest of its last such connection and the end of its last hour. Every connection is counted in an hour of its session before it goes by its age, and an hour is kept for a year, so none of the session's can lie outside.
  - A contact that was over before then, or began after it, stands as it is.
  - One that began before it keeps when it began. Its last sighting is that of the connections still stored, and where there are none, its first.
  - One that began within it is what the connections still stored say, or goes.
- *The first contacts,* the agent's and this Mac's, are worked out again as in step 5.

**What is left for anyone else** is what it would have been had the browser never been there, as far as the rows still stored can tell. Where older ones have expired, a connection may be called the first when a forgotten one came before it. In four more ways what is left can then differ, and none says where a browser went:
- A connection may still say that its place was not new, where what was there before it has expired. That was something else, and then it is true, or a connection of the browser's that was gone before anyone knew what it was.
- A contact of another actor's own may have been kept for longer, and so begin earlier, where a connection of the browser's was taken for that actor's for a time, or was the agent's in a session that is a browser's.
- A place that something else reached too may keep the first or the last time of a cleared connection that had already gone by its age. No read gives a place's times today.
- A contact of the agent's at a place that an honest session reached could keep when the browser's session was first there, if a connection moved from one session to the other more than thirty days after it began: its hour would then go on counting it under the session it had. The pipeline settles who made a connection within minutes of its end, so none should.

A connection whose answer changed takes a new revision, so that a reader meets it again. An answer that was not known stays so.

**A clearing cannot be undone, so it rests on the list being right.** It runs every day and goes by path as well, and a wrong list would clear for good where programs went that are no browsers. The list is to be made only from the signatures that ship with Sight, the person's own default browser, and the apps the person added in Settings (`../decisions.md` #175, which narrows #98). That an app has registered itself as able to open web links puts it on no list. Nothing fetches a list today, and nothing in the app makes one yet (M2-34).

**What clearing by program cannot find:**
- A renamed copy whose signature was never read at that path. Its far ends go with the connection's record, by its age (§15.11).
- What a copy whose signature was not read stores later on a day whose work is done. The next day's work clears it, or the next start. Before an uninstall that keeps the record, `finishClearing()` does (§18).
- A program none of whose connections is still stored. The minutes of the actor it connected for go a day later at the latest. That actor's hours go on saying what kinds of place it reached, for up to a year, and never a host or an address.
- A program that a process became by `exec` after it had connected as another. The store has only the first program it met there, by the process's number and start, so a list that grows by the second one clears neither. Its far ends are given, and go with the connection's record, by its age. Open.

**What clearing by session cannot find:**
- A session whose app joins the list by its place alone, more than 31 days after the session has ended: by then nothing says where its program was (§15.9). Its hours go on saying what kinds of place it reached, and never a host or an address.
- The first sighting of a contact that a cleared session made and an honest one kept alive, where the session's last connection there was over a year ago and its hours have gone. That a place was reached then is all it says, and not by whom.

**While a clearing is owed, nothing stored says where anything connected.** The file can hold where a listed browser went for a while: at a start with a list that has grown, while a scrub runs, after one that failed, and once the daily search has found something. Sight never shows it from there. So six reads fail with `FlowReadError.clearing` (§15.7), from every start on and from the moment a list is named or the daily search finds something, until a clearing has succeeded. After an erase the pipeline names the list again, so they fail for a moment then too.
- *All connections, not only the browser's.* A minute stored for macOS names a place and not the program that went there, so nothing says which rows to leave out.
- *A read already under way is refused too,* at its end: what it read is from before the clearing.
- *What a page can still show:* when Sight was looking, the sessions, how many connections are missing, and when the history was erased. What is live does not come from the store. The error, and `FlowStore.clearing` without a read, say whether the store is clearing now or could not, and how much room the disk needs where that is why.
- *What it does not cover.* What nobody has recognized yet is given until it is: a renamed copy's far ends until its signature is read and the revision written (§15.9), and those the next daily search will find. A read that began some milliseconds before such a revision was written gives what was stored then.
- *What keeps it so.* One function makes the reader that can give a far end, and it asks first and at the end. `FarEndReadRuleTests` reads the sources: a statement that names a far end, used anywhere else but where the store writes, fails it. `FlowStoreClearingReadTests` plays lists, failures, starts and reads in 60 random orders.

**A clearing by a list is three transactions at the most, however long the history:** one for the apps, then one for the programs and one for the sessions, each where its search finds any. Cut into more, the pipeline would have to know which connections were cleared so far, a later list could meet the first one half applied, and a crash would leave contacts and first contacts that rest on places already gone. Each of the three is whole or it is not there. No actor has something to clear in two of them. A stop between them leaves what came before cleared and the rest as it was; the six reads go on failing until the last is done, and the next call does the rest. The log is emptied after a failure too, so that nothing the earlier ones cleared stays there. The day's search has two of them at the most, for the programs and for the sessions. What each costs:

| Cleared, of thirty days | The file | Processor | The writer held | Written | The log | Room asked for | Memory |
|---|---|---|---|---|---|---|---|
| An app, 900,000 connections | 1.09 GB | 40 s | 124 s | 1.80 GB | 0.80 GB | 1.11 GB | 21 to 47 MB |
| The same, 3,600,000 | 4.39 GB | 208 s | 391 s | 6.80 GB | 2.92 GB | 4.43 GB | 25 to 53 MB |
| Two in three of macOS's programs, 600,000 | 1.09 GB | 37 s | 58 s | 1.71 GB | 0.73 GB | 1.11 GB | 34 to 62 MB |
| The same, 2,400,000 | 4.39 GB | 232 s | 472 s | 5.54 GB | 2.63 GB | 4.43 GB | 77 to 116 MB |
| An app of 909 connections a day, 27,275 | 1.12 GB | 12 s | 26 s | 0.87 GB | 0.20 GB | 1.14 GB | 21 to 49 MB |
| The sessions of one agent's program, 42,000 | 1.12 GB | 12 s | 28 s | 0.65 GB | 0.18 GB | 1.15 GB | 28 to 60 MB |
| The same, 168,000 | 4.52 GB | 71 s | 157 s | 2.64 GB | 0.73 GB | 4.57 GB | 67 to 99 MB |
| All sessions of an agent, 378,000 | 1.12 GB | 21 s | 68 s | 0.96 GB | 0.33 GB | 1.15 GB | 45 to 69 MB |
| The same, 1,512,000 | 4.53 GB | 129 s | 365 s | 3.83 GB | 1.30 GB | 4.58 GB | 110 to 142 MB |

- *What was measured:* `FlowStoreProgramMeasurementTests`, with a made-up year of 100,000 connections a day, and one of 400,000. The Mac was very busy, with a load between 70 and 249, so the time by the clock is long and differs from run to run. The year has 200 sessions a day, or 800, of 50 programs. A larger file, a longer history and a slower disk were not measured, and neither was a list by which apps, macOS's programs and sessions are cleared together: the writer is then held for each of them.
- *Few connections cost more each.* Theirs lie among all the others', a page or more for each of them. So the small app took a third of the processor time of one with 33 times as many.
- *Memory* is what the process held before, and at the most. A long history does not need much more of it than a short one, since a statement changes 500 rows at the most, nothing sorts all that an actor has, and pages that were changed are written out past 5,000 of them (20 MB), not past 20,000 as the system's SQLite does. That writes no more to the disk, and takes about a tenth more of the processor. With one statement for all of an app's connections, the smaller file had taken 657 MB.
- *The writer is held for all of it.* Every other write waits, vitals' too, and the pipeline holds what arrives (§15.9). Reads go on, but for the six above. Emptying the log afterward took less than 0.1 seconds.

**The first start after an update that lengthens the list** is where a clearing can take that long: thirty days of an app are stored that is on the list now.
- *What a person sees.* The window is to be there at once with what is live, and never to wait for the store: the pipeline runs beside it. Past connections are not shown until the clearing is done, and a page can say so (above). Where nothing on the longer list is stored, that is only for as long as the two searches take: for the programs 0.3 seconds at 1.1 GB and 1.7 at 4.4 GB at the most, and for the sessions 0.2.
- *What can be missing.* The store is given the list before anything else (§15.9), so no provider's run is open meanwhile and nothing of one is read. Its stream keeps 8,192 events. At the pace of this made-up history, 100,000 connections in ten hours, each with a start and an end, those are 24 minutes; at four times that pace, 6 minutes. What comes after them makes a gap and a resync, which says "not observed" and never "quiet". So with the times above the smaller file leaves no gap. The larger one, where the writer was held for 6.5 to 8 minutes after a search and a count of half a minute, and the files are rebuilt after it for up to a minute (§15.11), leaves one of up to 3.5 minutes.
- *While Sight runs,* a list that changes leaves the provider being read until the queue is full as well: 16,384 changes, three for each connection still held, which are 33 minutes more at that pace and 8 at four times that.
- *Not measured:* such a start in the app itself, which starts no pipeline yet, and how large real histories are. Every figure here is from a made-up year.

**On a disk with too little room it is not begun.** Until the transaction is written back the log holds every page it changed, each once, and nothing else grows. So before anything is changed the store counts what there is to change and asks the volume for its free room, and goes on only where the log is sure to fit. It counts as if no two rows shared a page: five pages for a connection, ten for a contact, eight for a minute's row and four for an hour's, but never more than the file has, and 16 MB to spare. So it asks for more than it takes: for a large app or many programs for as much as the whole file has, of which the log then took about two thirds (above).
- *It is tried again by itself:* by the pipeline a minute after the first failure, then after twice as long each time, up to an hour, and at once when the list changes or Sight starts. The daily one is tried again after ten minutes, and up to an hour.
- *Meanwhile* the reads above are refused. While a list is owed the pipeline writes nothing either: what arrives waits in its queue, then with the provider, and then makes a gap (§15.9). After a failed daily clearing it goes on writing.
- *The day's deletions go on,* and are what bounds how long such a far end stays in the file: until the connection goes by its age, which is 30 days after its end where Sight runs at least once a week, and later where it does not (§15.11). They need a few MB of room at a time. On a disk with no room at all they fail as well, and then nothing bounds it. It is still not shown. Making room ends it, and so does erasing the history, which needs little (§15.11).
- *A disk that fills up while it runs* makes it fail whole, and nothing is changed. The log then keeps the room it took for as long as the disk is full, since macOS refuses to make a file smaller there too. Measured on an APFS volume of 260 MB with 60,000 connections, where the store was kept from asking first: three attempts left every row as it was, and the log had 9.4 MB after each. Once 1 MB of something else was deleted, the next attempt emptied it, though that one was not begun. `FlowFullDiskTests` does this on a volume it is given, and is not run otherwise.
- *The compaction after it* needs more, twice the pages in use. Where there is room for the clearing and not for that, stray copies of what was cleared stay until there is, and that is said (below).

**What was cleared stays cleared.** A later record of an open connection whose far end is not kept may still carry it, since whoever wrote the record need not know of the clearing. The store takes its counts, its times and its end, and leaves out what it says of either end and of the host. A revision never brings a far end back either (§15.7). The other way round, a record that says "not kept" of a far end the store has is refused: only a revision or a clearing takes one away. The pipeline holds what waits to be written to the same list once the store has cleared, before the next batch (§15.9), since a first record with a listed browser's far end is refused.

**Nothing left in the files.** Clearing a row takes its values out of the tables, and not every copy out of the file. When SQLite moves rows between pages, the old copy can stay in the unused part of a page. Three things together leave none:
- *What is deleted is overwritten* (`secure_delete=ON`, on always). The system's own setting (`FAST`) leaves a page that becomes free as it was. Neither setting reaches the unused part of a page.
- *The log is emptied* into the file (`wal_checkpoint(TRUNCATE)`) right after the transaction.
- *A compaction* rebuilds the file from its rows (`VACUUM`) and empties the log again.

**When a compaction is owed, and when it is paid.** The rule is for every table in the file but the two that hold a person's own answers, which have a clean-up of their own (§16):

| What was deleted | Owed | Paid |
|---|---|---|
| *Something cleared:* what a person erases or takes back, and what Sight may not keep, such as where a browser connected | Always, and marked in the same transaction | At once after a scrub or an erase. After a revision, ten minutes after the first that asked, once for all that asked meanwhile. Otherwise when the database is next opened, before anything else has it. A quit gives up one that is under way, while it still can (below), and begins none. Only a quit that asks for it tries once (`FlowPipeline.stop(rebuilding:)`), as when Sight is removed and its record kept, since no start may follow |
| *What went by its age* | Once in thirty days (§15.11), marked too | Ten minutes later, while Sight runs. Every quit gives up one that is under way, while it still can (`prepareToQuit(rebuilding:)`, below), a start does not wait for one that is owed, and it is then paid ten minutes after the first write |

So while Sight runs, and unless a compaction cannot run, a stray copy of something cleared stays for ten minutes at most (`FlowStore.compactionInterval`). A scrub that cleared nothing only empties the log. A caller that is cancelled does not stop a compaction that it began.

**The mark** is a number in the file's header that SQLite keeps for the application and does nothing with: `PRAGMA user_version` is 1 for something cleared, 2 for age alone, and 0 for nothing. A larger one, which a later version may write, counts as 1. Age alone never takes the place of 1. Nothing else uses the number: GRDB never reads or writes it, and its migrator keeps a table of its own. It is set back to 0 once the files are rebuilt and the log is empty. A crash just before that costs one compaction too many.

*Whoever else has the file open sets the same mark,* and a 1 over a 1 can't be seen. So the mark is set back only where nobody else has changed the file since the rebuild began. SQLite tells that: `PRAGMA data_version` gives the writer's connection another number once any other connection has committed, in this process or in another, and its own writes, a rebuild included, leave the number as it is. The look and the setting back are one transaction. Where somebody else has written, the mark stays and the files are rebuilt once more, which is one time too many if nothing was cleared. The deletions that the store makes on a connection of their own (§15.11) count as somebody else's.

If the mark is ever lost, as when another tool changes that number in the file, no data is lost, but a stray copy left by a crash stays, and nothing says so, until a later compaction.

**After a crash or a quit** a stray copy of something cleared stays until Sight is next opened, and no longer. `SightDatabase.open(at:)` reads the mark, and when it is 1 runs the compaction before anything else can read or write, vitals included; opening then takes that much longer.

**A quit can give a rebuild up only in its first part.** `VACUUM` first makes a copy of the database in a temporary file, then writes it back through the log. A cancel ends the copying within moments. SQLite does not end the writing back for it, and the last writes of the quit wait until that is over. The file is then rebuilt and kept: its log is emptied, and the next start has nothing left to do. How long a quit waited for its last writes, measured on a busy Mac:

| When the quit comes | Database of 300 MB | Of 900 MB |
|---|---|---|
| The copy is being made | 0.03 s | 0.03 s |
| The writing back has begun | 1.6 s | 6.3 s |
| Half of it is written | 1.1 s | 7.0 s |
| The file is rebuilt | 0.02 s | 0.13 s |
| *The whole rebuild, for comparison* | *2.4 to 3.7 s* | *7.1 to 9.9 s* |

The app allows its quit two seconds in all, and then goes on without it. So a quit in the second part of a rebuild can lose what waited to be written, about the last fifteen seconds of connections. That time lies inside the gap that the next start writes (§15.9), so history says that Sight was not looking. Nothing else is lost: copies of the files taken half-way through the writing back opened with every row.

**Reads go on while the file is rebuilt.** In WAL mode `VACUUM` writes its result to the log like any transaction, so only other writes wait for it. Only the emptying of the log has to be alone with the file, and new reads wait for that. A read that is still open then holds it up, and the reads that come after it. Something cleared between the two steps is still owed a compaction.

**A compaction that could not run is said, never passed over.** The scrub's result and `compaction` give the reason: no room on the disk, the database busy with another process's read, not open, or something else. The tables are clear all the same. The compaction stays owed, its mark stays set, and the log is emptied all the same. Only on a disk with nothing free at all does the log stay as it is: macOS then refuses to make a file smaller too (measured on a small APFS volume), and the next attempt after something else was deleted empties it. One that cannot run when the database is opened does not keep it from opening; it is tried again ten minutes after the first write.

**It never fills the disk.** Before each one the store asks how much is free where the database is (`DiskRoom`), and begins none for which there is too little: twice the pages in use, one copy of them and the log that it is written back through, and 16 MB beside. It counts what macOS frees by itself when it is needed (**Verify** on a disk that is nearly full). Where the volume does not say, it is tried. One whose file is rebuilt and that has only the log left to empty needs no room.

**How long it waits after one that could not run,** for whatever reason (`CompactionWait`): for something cleared ten minutes, then twenty, forty, and an hour from then on; for age alone a day. A start tries one owed for something cleared whatever the wait, and so does a quit that asks for it. If something is cleared while one owed for age waits for its day, it waits ten minutes from then. Until one succeeds, `compaction` says why the last did not, and after that nothing is left of it.

Measured with made-up days in which the browser's addresses come in no order and rows grow after they are written (`SIGHT_MEASURE=secure-delete`; the system's SQLite, 3.54). The figures are copies left in the file, of the browser's host name and of its addresses; the log held none each time:

| Browser connections cleared | `FAST`, log emptied | `ON`, log emptied | After the compaction |
|---|---|---|---|
| 4,800 by a scrub | 14 and 3,768 | 14 and 18 | none |
| 80,000 by a scrub | 38 and 62,640 | 38 and 73 | none |
| 4,800 by revisions | 0 and 89 | 0 and 2 | none |
| 80,000 by revisions | 0 and 166 | 0 and 10 | none |

**What it costs:**
- *Overwriting, on ordinary writes.* 100,000 connections in 5,002 commits: 2.36 GB written with either setting, under 0.1% apart, and no difference in CPU time beyond that between two runs with the same setting. A day of 250 vitals series: 326 MB written against 301 MB, 8% more, all of it in the jobs that delete. A plain pull writes the same.
- *A compaction* writes up to three times the size of the rebuilt database: the copy, the log and the file. A database of 170 MB took 1.5 seconds and 510 MB of writes, on a Mac busy with other work. While it runs it needs free space for two more of the database: the copy, which is in the user's temporary folder, and the log. The app's memory grew by 18 MB. With the copy in memory, as the store's sorts are, it grew by 270 MB, so for this statement alone the copy goes to a file and changed pages are written out early.
- *Other writes wait for it*, vitals' too, from its first moment to its last. Whoever writes must hold what arrives meanwhile and drop nothing: a wait here is not a gap in what Sight saw. Reads wait only while the log is emptied: 0.02 seconds at 1.1 GB and 0.10 at 4.5 GB. One that is owed when the database is opened holds everything, since nothing else has the database yet.
- *It grows with the store.* 1.1 GB took 10 seconds and 3.0 GB of writes, and 4.5 GB took 61 seconds and 8.1 GB, on a very busy Mac (§15.11). So the pipeline keeps revisions onto a browser rare: it hands over no far end while its connection may still turn out a browser's (§15.9), and counts those it had to take back.

As with erasing (§6), no program can promise what an SSD keeps in blocks it has not reused, and a backup or a local snapshot made earlier keeps what the file held then.

### 15.9 The flow pipeline

The pipeline is what calls `FlowStore` (M2-07's fourth piece). It reads the connection providers (architecture §16) and the session feed (architecture §16.10), joins each connection to who made it, and hands the store rows, gaps and minutes of coverage. It is in `SightFlows`, in two parts: `FlowCore`, a value that decides everything and is told what happened and when, and `FlowPipeline`, an actor with a task for each stream, one that asks the session seam, one that calls the store and one that waits. It reads no clock of its own: the app hands it the time (`FlowClock`), the browsers, the agents' names and the person's user ID. Nothing in the app starts it yet.

**A connection waits until it is known whether it is a browser's.** The whole connection is held in memory, not only its far end, and nothing of it is in the store or in the queue to it meanwhile. Its process is asked about 0.4 seconds after it was reported, and then every second.

Each asking is three questions to the one session service, all answered from memory: who is behind the process, the latest records of it and of those above it (architecture §16.10), and who is behind it again. Where the two answers differ, news came in between, and the records may not be what the answer rests on: it counts as no answer, and the process is asked about again. On 24 December 2026, on one busy Mac (Apple silicon, release build), sixty processes due at one moment, of 1,500 held, had their answers after 2.0 ms at the median of 50 rounds, and 12.6 ms at the longest; the records alone of the longest line that is followed, 33 of them, took 11 µs (`FlowPipelineAnswerCostTests`).

| What is known of the connection | What happens |
|---|---|
| It is in an agent's or a bot's session, and the program that session was recognized by is no listed browser's | Written with its far end, whatever program made it |
| It is in an agent's or a bot's session, and the program that session was recognized by is a listed browser's | Written, its far end not kept, whatever program made it |
| It is in no session and the answer has lost none, its actor is known, and neither where its program is nor its signature could be a listed browser's | Written with its far end |
| It is in no session and a listed browser's | Written, its far end not kept |
| It is in no session, and its actor, or its program's path, is not known; or its signature is missing and could be a listed browser's | Held |
| It is in a session, and nothing is known of the program that session was recognized by; or that program could be a listed browser's, as while its signature is to come | Held |
| It is in no session and nothing about its program is a browser's, but the answer says that it may have lost a session (`mayHaveLostSession`) | Held |
| Still so after 15 seconds; or it is the oldest when 4,096 are held and another comes; or Sight quits; or the provider named no process, so nothing will ever be known | Written with what is known, its far end not kept, for good |

**A session is a browser's by the program it was recognized by** (M2-30). A person can say that a browser is an agent, and a registry's rule by path can find a listed browser's program under another name. Such a session is the browser it is, and so is all it does. In every other session a browser that the agent starts is the agent's activity, as `../decisions.md` #98 has it. `BrowserList.standing(of:)` says which it is, for the pipeline and for whatever else asks. The first row that fits counts:

| The program the session was recognized by | The session |
|---|---|
| Its signature is on the list, whoever named the agent and whatever rule found it | A browser's |
| It is in an app that macOS lists as able to open web links, and the person named the agent | A browser's |
| The same, and the registry named the agent | Not a browser's: an app says that of itself, and nothing an app says of itself may hide an agent's activity |
| The store let go of its path by its age, and what is left of it does not rule a browser out | Not to be told any more (below) |
| Its signature is still to come | It could be a browser's |
| Its signature cannot be read | It could be one's if its file has the name of a listed browser's program |
| Its path is missing or was cut, and the person named the agent | It could be one's |
| Nothing is known of it | Not known |
| Anything else | Not a browser's |

- *The program goes with the answer.* `FlowAttribution.rootProgram` has the session and the program it was recognized by, in one box that all the connections of a session share, so a session cannot be named without saying what is known of its program. It is never the program the session's first process runs by now.
- *An answer that does not know takes nothing back.* "Not known" is said of one answer and not of the session: another process's answer may know it, or the same one's earlier answer. So where a connection of the process, or the sessions the pipeline remembers, have the program, it is used; and what was written for that session stays. What was written under another name, a program's or another session's, goes: whose it was is then known to be wrong, and nothing says that the right one is no browser's.
- *It is the honest agent that pays.* A session whose program is never known keeps no place it connects to, for as long as it runs. The seam gives the program of every session it holds, so this is for one that it had to let go of, or whose first process it never saw. It is counted by itself (`rootNotKnown`), and is zero in every made-up world in which the seam has the memory the app gives it.
- *An answer that may have lost a session rules no browser out.* The seam says so of an answer of no session when it let go of something for want of room, and of some processes after the registry or the person's word changed (actors-and-agents §2). The session may have been a browser's, so no far end is kept, and that is counted by itself (`sessionMayBeLost`). The connection's own program is asked about first: a listed browser is one at once, whatever was lost. And the doubt is that of one answer. It takes back what was written on an answer that was not final, and nothing that had its final one.
- *What that costs.* With the memory the app gives the seam, next to nothing: in 100 made-up worlds of that kind 26 of 29,379 connections had such an answer at the end, all of them after a change of the lists. An agent loses a place by it only when the seam names its connection in no session, and in these worlds none did. But once the seam's memory has let go of one process, every answer of no session that it works out from then on says so, for as long as Sight runs: no program outside sessions that starts, or has news, after that keeps where it connects. In worlds with hardly any memory that is most of them. With the default (`SessionEngineLimits.memoryCapacity`) no stream that keeps its contract gets there: the memory has room for twice all that the stream may hold at one moment, 24,572 processes, so even when every program is replaced by as many between two looks it lets go of none (actors-and-agents §4, The memory). After a change of the registry or the person's word there is another cause, which no room cures: when the process table lets go of exits at its limit (`exitedLimit`), a program below one whose starter is gone from the table says the same, for as long as it runs.
- *The store asks again,* by the program on the session's row (§15.7), and refuses a far end that the pipeline should not have handed over.
- *A path goes before its session does.* The store lets go of where a session's program is 31 days after the session's end, once nothing it still has one by one or by the minute says where the session connected (§15.11). For an agent the person added, whether its app opens web links can then not be told any more (`pathGoneByAge`), and nothing new of the session is stored with its far end. That is said apart from a path nobody ever knew, since a clearing is to leave such a session alone: else each day's search would find every honest agent whose path went by its age, and clear it.
- *What that leaves, a stated limit.* When an app joins the list by its bundle alone more than 31 days after a session it was the agent of has ended, nothing finds that session any more. Its hours go on saying what kinds of place it reached (a service, this Mac, one that is not recognized), for as long as hours are kept, and never a host or an address. The signature stays with the session, so an app that joins the list by its signature is still known.
- *One thing the clearing by program asks is not asked of a session:* whether another process at the same path was read as a listed browser (§15.8). It could matter only where a provider says that it can never read a signature (reason 1, "not covered"), since a session whose signature was only not reported keeps nothing anyway. No provider says that today. The first that does brings the question back.
- *What such a provider would change is held already.* A program whose signature it cannot read counts as no browser's where its file is not called like a listed one, so where its session connects is stored. A later run of Sight whose provider can read signatures may then find a listed one, and the session is a browser's though the list never changed. The row learns it with that run's first word of the session, and nothing more is stored of where it connects. What was stored before is cleared by the day's next search or at the next start, and is given until then. The other way round, a run that cannot read the signature hands over far ends of a session whose row has a listed one. It does right by what it can know, so nothing is refused, and the store leaves them out and counts them (§15.7). `SessionUncoveredSignatureTests` plays both.
- *A stated limit: for how long that is given.* From the moment the row learns the listed signature until the next search, the reads still give where that session connected before. That is just under a day and a minute at most, while Sight runs and the Mac is awake: the search comes with the first call of the jobs in the next UTC day. It is longer by any time the Mac sleeps, and by a search that fails and is tried again. The next start ends it sooner. Today there is no such moment: no provider answers "not covered" of a signature, and one that is only not reported keeps nothing. **So before any provider may answer that, the write that teaches the row (`FlowWriter.teach`) has to close the reads and make the clearing due at once,** with a test. The next call of the jobs then clears within a minute.
- *The store clears by it too,* with each list it is given and once a day (§15.8): a session whose program joins the list after its connections were stored loses where they went. A program that is taken off the list again gets nothing back, and what its session does from then on is stored.

**What else holds of the wait:**

- *In doubt less is kept.* A signature that names a listed browser counts though it was not checked, or no longer matches the file. It does not count when the check showed that it does not lead to Apple, or when it is ad hoc, since anyone can write any name in those.
- *Never the other way.* A far end that was not kept is never stored later, whatever is learned. A later answer still corrects who made the connection. Nor is a remote address taken that comes only with a later record while the connection is held: the first record says what there is to keep.
- *It makes no contact.* So when the same program connects to the same place again and its far end is then kept, that reads as its first contact there.
- *A program can use this to hide where it goes from the stored history*: by opening more than 4,096 connections at once, or by naming its file like a listed helper with a signature that cannot be read. That it connected, when and how much moved is stored all the same, and the places are shown live.
- *Why 15 seconds.* It is three looks of the sampling provider in the background: one finds a new process, its signature is checked after it, and the next look reports it. Where many processes start at once some signatures come one look later still.
- *What it costs.* A row that is held is stored up to 15 seconds later, and a crash's gap starts that much earlier. What is shown live waits for neither.
- *It is counted* (`FlowCounts`): the far ends kept, by what ruled a browser out (a session, a verified signature, or only the program's place), and those not kept, by why (a browser, the time limit, the room limit, quitting, no process, and, whatever ended the wait, a session whose program is not known and an answer that may have lost a session). The counts are numbers only.

**Where a browser went is in memory only** (`recentFarEnd(of:)`): while its connection is open and for ten minutes after it ended, 1,024 ended ones at the most. It is dropped at a quit and at an erase, and is never logged. The same holds for any other connection that was written with its far end not kept.

**One provisional answer, one final one.** An answer is final when no signature it rests on is still to be read, or when none will come because the process is gone. The signature of the program its session was recognized by is one of those it rests on. Both the records and the seam must say so: the records reach 32 links up and end at a process that is no longer held, and the seam knows what the answer rests on beyond them (`ProcessAnswer.awaitsSignature`). A row written on a provisional answer is asked about every five seconds while it is open and revised once (§15.7). A first record that still waits to be written when the answer comes needs no revision: it is made what it would have been.

**What turns out a browser's is taken back.** A program can be ruled out by its place and its signature then name a listed browser; or a browser is first believed to be in a session. From the moment an answer names a browser, though it is not the final one:
- *What waits in the queue* goes out without the far end, so the store never has it. It is looked for there by its process, so it is found whatever else is remembered of its connection, and also when its own answer was final, since the process may run another program by now. What an agent's or a bot's session did by a final answer stays: it is theirs, whatever program the process runs later. It goes only when a new list makes the session itself a browser's.
- *What is being written* is left alone. Should the write fail, what it held is put right before it is tried again. If it succeeds, the store has it.
- *What the store has* is cleared by a revision, whether the connection is open or has ended, and that makes a compaction owed (§15.8). It does not wait for the next regular batch: it is written with what waits before it, at once, or as soon as a write under way is over. A store that fails is asked again after 15 seconds, as always. Nor does it wait for room in the queue, so the queue can go over its limit, by one such revision at most for each connection that is open, remembered or being written.

*It is taken back a hundred at a time.* While the store clears, every other write waits: the vitals' rows, the next batch and an erase. Reads do not. A batch therefore ends with the hundredth far end it takes back, and the next follows at once, with room for another write in between. For each one cleared the store looks through what it has of the process and works the place out again from all its rows, so the first batch is the dearest. Measured in a release build with 4,096 ended connections of one process, as many as are remembered, on a Mac that was busy with other work (load averages of 75 to 100):

| The 4,096 went to | The first batch, processor time | The longest hold in two runs | All of it in two runs | The longest hold without the limit |
|---|---|---|---|---|
| Each its own place | 0.06 s | 0.13 and 0.53 s | 2.6 and 5.0 s | 1.9 and 4.9 s |
| 250 places | 0.06 s | 0.13 and 0.28 s | 2.7 and 4.1 s | 2.1 and 3.8 s |
| One place | 0.19 s | 0.57 and 1.12 s | 8.2 and 19.9 s | 7.3 and 16.7 s |

The 1.12 s is most likely what the busy Mac added: it was one of the later batches, which do less than the first, and the first took 0.51 s in that run. All of it takes as long as before, in 41 short pieces. `FlowClearingTests` holds the first batch to the steps it takes in SQLite, which are the same under any load.

To take a far end back the pipeline remembers the connections that have ended and were handed over on a provisional answer: which connection, its process and its actor, and nothing of where it went. While anything of one waits to be written, it is never let go of. Once all of it is written it is remembered until ten minutes after its end, and 4,096 of them are; both are looked at whenever a write is over and every 15 seconds.
- *Why ten minutes.* A signature is expected one to three looks after its program starts, which is within 15 seconds. Ten minutes leaves 40 times that for a Mac that is busy or was asleep. After it an answer is no longer likely, and each process still waited for costs a question every five seconds.
- *Why 4,096.* It is as many as are held before they are written, and takes some 400 KB at the most. Those of which something waits come on top; the queue bounds them, and all together take less than 2 MB. Only a connection whose program's signature was not read yet is remembered.

A row is revised once. So when an answer that was not final took a far end back from the store, what the final one adds is not stored.

**What can remain, and until when.** A renamed copy of a listed browser can still keep a far end in the store:

| Why it was not taken back | Counted as |
|---|---|
| No signature: the process was gone before its signature was read, or the provider cannot read it | `unsigned` |
| No signature had come ten minutes after the connection's end, and all of it was written | `timeLimit` |
| No signature yet, and more than 4,096 that are written were remembered: the one that ended first was let go | `roomLimit` |
| No signature yet when Sight quit | `quitting` |
| Sight crashed before the signature came, or before the clearing was written | Not counted: nothing is left to count it |
| The signature came, and the clearing did not reach the store: Sight quit while the store failed, or the store refused it, which is a fault in Sight | Not here. It is in `farEndsTakenBack.afterStored` like one that did, and a refused one also in `changesRefused` |

The counts (`FlowCounts.farEndsUnsettled`) are of the connections of every program so left, not of browsers: which of them are a browser's is just what is not known. Such a far end stays until the store is next cleared by program (§15.8): at each start, whenever the list changes, and once a day. That can only go by what is stored of a program: where it is, and its signature if one was read for any process there. A renamed copy whose signature was never read is not recognized by it either, and its far ends go with the connection's record, 30 days after the connection's end.

One more can remain and is not counted. When a program is replaced by a browser under the same process ID, and the session seam still gave the old, final answer when it was asked, the first connection keeps its far end once it is stored, or is being written: a row with a final answer is not revised. While it waits it is put right like any other, unless that answer gave it to a session. That leaves one narrow door, and it is accepted: when a session's own process becomes a browser and the seam still gives the old, final answer, what connects in that moment keeps its far end, since it reads as the session's.

**Of a session that is a browser's more can remain**, since only the session seam says that a program is in one. None of it is counted:
- *What the seam cannot put right once a signature is read late:* the few cases listed in actors-and-agents §4 (Members, "Stated limits", and the two cases named above them).
- *A program that nothing Sight saw ties to the session:* the browser's signature was never read, or a process between the two was gone before Sight saw it. It is decided by its own program, or by the session it is found in.
- *A connection that was over before its final answer came, of a session that only a later list says is a browser's.* It kept its far end by the list in use then, and one that is over is not revised for its session alone. So its row still names what the answer before did, and nothing finds it by the session once the list says more.
- *A program whose session the seam let go of* for want of room, and that the seam then names in another session, such as the one around it. Its answer says nothing of the loss. With the memory the app gives the seam this never came up in the made-up worlds. Named in no session, its answer says that it may have lost one, and nothing is kept.

**What a browser started before its own signature was read is not among it.** When the signature comes the seam answers again, in the same moment, for every process whose answer rests on it, whether that named no session until then or another agent's, as when the browser runs inside an agent's session. The answers before were not final, so what was written on them is taken back as above.

**The store is asked for one thing at a time, in this order:** the list of browsers, what the last run of Sight left, each provider's run, and then batches of 2,000 changes at the most, every 15 seconds or as soon as that many wait. A batch also ends with the hundredth far end it takes back (above). When the app asks for it (`writeWhatWaits(atMost:)`), what waits is written at once, and what came while an earlier batch was being written right after that. The call comes back when the store has it, or did not take it: a step that failed is not tried again for the asking. During a stop or an erase it comes back at once: the stop writes what waits itself, and the erase lets go of it. It also comes back at its limit, as during a clearing, so that the pages are told once a minute whatever the store is at; what waits is then written once the store gets to it. A step that failed is taken again after 15 seconds with all it had, but for a clearing by the list, which can take minutes and gigabytes: after one minute, then after twice as long each time, up to an hour (§15.8). When a batch is refused, what is refused is found by halves and left out alone, and counted; it is a fault in Sight. A run that is refused is given up, and the other providers go on.

**The app's first pull comes after the runs are opened** (§7). `waitUntilOpen(atMost:)` comes back when the store knows this start's run of every provider and has been given the end of what the last start left. It looks once a second. On a full disk the clearing before it does not end, so the wait has a limit, which the app sets. Some of what the last start left can still be open when it says yes:
- where the store did not take the ends, which are tried again after 15 seconds;
- where a provider's run was refused: its rows get no end in this start;
- sessions, which end at the session feed's first marker.

**How far a run was read** is said only in a batch that takes all that waits, and never past a connection that is still held. So if Sight stops at any moment, the next start's gap covers everything the store does not have. While nothing happens this is written once a minute.

**What ends a connection the provider did not end:**
- *A resync* that leaves it out: inside the resync's gap.
- *A stream that ended.* The provider is subscribed to again a second later, under the same run, with a `notRunning` gap from the last moment read; what the new opening leaves out ended inside it.
- *A crash, or a quit.* The next start ends what `leftOpen()` gives, inside the time from how far each run was read to the new run's start, and then the old run, at the last moment that is stored under it. That time is a `notRunning` gap up to the moment Sight started, and from there to the new run's start a `notLooking` one, as when opening the database took minutes. An ordinary start opens its runs within five seconds, which is as long as Sight may go without a look at any time, and then the whole of it is one `notRunning` gap. A provider that is no longer read has its runs ended at once. A session the last run left is ended at the session feed's first marker, unless the feed still has it.

A quit first tells the store, which gives up every rebuild of its files, but for the one that a quit may ask for. One that is already being written back cannot be given up, and what follows waits for it, for seconds with a long history (§15.8). Then it writes what is held and what waits, and ends no run: the next start finds its rows as it would a crash's. What a failing store does not take then is lost, and that gap covers it. The last writes are made though the caller is cancelled. A quit and an erase both wait for each provider to come back from what it was asked, so a provider that never does would hang them. Both also wait for a clearing by the list that is under way, and a quit tries one that is owed once more, since nothing else is written before it: with a long history that is minutes (§15.8). A quit that is cut off meanwhile leaves none of the clearing, and the next start begins with it.

**When there is no room, the reading stops and nothing is dropped.** The write queue holds 16,384 changes, with two places kept for each connection that is held. While it is full, or an opening is still being applied, the provider's events stay where they are, and its own way of falling behind says what was missed: a gap, then a resync (architecture §16.5). A provider whose stream ends again meanwhile is not read again until the opening before it was applied. Only revisions that take a far end back go over the limit. So a slow store, or one that is compacting, makes a gap only once the queue and the provider's own buffer are both full.

**What the pipeline takes in memory.** A full queue takes about 8 MB. The most is reached when the queue is full, the store takes nothing, and every connection that is open, remembered or being written turns out a browser's at once. Worked out from the size of a change (488 bytes) and the limits, the queue then takes 15.0 MB with one provider and 19.0 MB with two, for 30,670 and 38,860 changes, without the text a change points to, such as a path or a host; a test holds it under 16 and 20 MB. The program a session was recognized by is held once for all the changes of the session. Measured at the real limits with 28,631 and 36,856 changes, and with made-up paths and hosts, when a change took 8 bytes more:

| | One provider | Two |
|---|---|---|
| The queue, what is filled, with its text | 15.2 MB | 19.6 MB |
| All the pipeline holds, what is filled | 20 MB | 29 MB |
| All the pipeline holds, as allocated | 23 MB | 45 MB |

So the figures to plan with, for the whole pipeline at its worst, are 24 MB with one provider and 45 MB with two. The last two rows differ because the queue grows by doubling: the rest is reserved and not touched. It keeps that room after a stall is over, until Sight quits.

**When the list of browsers changes**, every connection decided from then on is decided by the new one. The store is told at once, whatever failed before, and before anything more is written. From then on, and until it has cleared, no read gives where anything connected (§15.8). Once it has cleared, what waits in the queue is held to the same list. If the clearing fails nothing is forgotten in memory either, so memory and rows always agree. The store also clears a connection stored for another actor, such as macOS, whose program joins the list by its signature, and those of a session that was recognized by a program of the list (§15.8). The pipeline is not told of what the daily clearing takes. It need not be: a later record of such a connection keeps its far end cleared, whatever the record says.

Sessions follow the list too. With every change that waits, and every connection that is open or remembered, goes the program its session was recognized by (`FlowOwner`). So from the moment that program is on the list, nothing more of the session leaves the pipeline with its far end, a later record of a connection written before included.

*The list, the agents' names and what recognizes the agents change in one call* (`FlowPipeline.change(to:agents:recognizing:)`). A program can leave the registry's agents for its browsers, or the other way round. Changed one after the other, there would be a moment in which it is neither, and where it connects would be stored under its own name. So the old list and the new one are in use together while the recognizer changes, and then the new one alone. Changes are made one at a time, in the order they were asked for, and to their end. A list has its signatures only from a pair that was checked against the agents (architecture §11.1).

**After an erase** nothing from before comes back. The providers are read again under new runs, a connection first seen before the erase is passed over for as long as it lasts, and a session still going on starts at the erase with its project and its host not kept.

**Time.** The pipeline goes by a time that no correction of the clock moves, and the store moves what it is handed (§7). Each run has one difference between that time and the provider's, taken when it is first subscribed to and kept however often it is read again. A minute of coverage is said only from when the store has the run: an earlier one reads as not observed. When the Mac sleeps, what was held for longer than 15 seconds is written at wake with its far end not kept.

**What holds it.** `FlowWorldTests` plays 200 made-up worlds from seeds, with late facts, slow and failing stores, streams that end, crashes, erases and changed lists, and holds the store to what the providers said, on the way and at the end. A world comes again from its seed, step for step (`WorldReplayTests`): neither the worlds nor the pipeline take anything in the order of a dictionary. `PipelineOverStoreTests` plays afternoons of the same kind over a real database, with sessions whose program's signature comes late, or that run another copy of it after a restart, and `FlowPipelineOverStoreTests` runs the actor itself over one. `SessionListWindowTests` does so with a real session engine too, and has an agent's program join the list before its session's connection is answered for, while it waits to be written and once it is stored, and leave the list again. All three search the database's files for where a browser went. `FlowWorldTests` has sessions that are browsers', honest ones that run browsers, and ones whose program is not known or comes late, each judged by what the world made it and never by the rule. `SeamWorldTests` plays 200 more through the real session engine, with programs started before their agent was recognized, signatures that come late or never, changed answers and changed lists, some with hardly any memory. It works out by itself whose each process truly is. It holds the first record of each connection, in every batch, to this: none says where a session went that the pipeline had been told is a browser's. At the end, with the memory the app gives the engine, no browser's session has a place but where the engine never said whose it was, and no other session has lost one of which it was known in time that it is no browser's. With hardly any memory, a place that a browser's session still has must be in a row that names another session. All five run with every build.

### 15.10 The jobs: the roll-ups

`FlowStore.runJobs(at:)` does the work that keeps the flow tables: it makes the roll-ups, and once a day it deletes what is past its time (§15.11). The app is to call it once a minute with store time (`SightDatabase.storeTime`), whether or not anything is watched. While store time may still be corrected after a start (§7) a call does nothing. Nothing in the app calls it yet.

**What is counted.** A connection counts in the minute and in the hour it was *first seen* in, once and with all it has: its bytes are those of its whole life, not those that moved in that minute. A minute has a row for each source, actor, session and destination, and an hour one for each source, actor, session and class of destination. A row says how many connections there were, for how many the first sighting is when they started, how many have ended, the bytes of those whose bytes are known, and how many connections' bytes are not known.

**A minute or an hour is only ever made whole**, from its connections as they stand now. Every change of a connection takes a revision (§15.7), so the job asks which connections changed since the revision it last reached (`rolled_through_rev`) and makes the minutes and the hours they were first seen in again. A connection written late, an end, a revision and a cleared far end all come that way, and no minute is ever finished. Making one again when nothing changed gives the same, and only the rows that differ are written.

**When, and how much at a time.** Every 15 minutes, and at the first call after a start. One step reads up to 2,000 changed connections, makes the minutes and hours of the first four hours it meets among them, and is one transaction together with the revision it reached. A call makes ten steps at the most, with the pipeline's batches in between, and the next call goes on from there.
- Four hours, because a step costs what the hours it makes again hold, and not what changed in them.
- What ends together ends in no order, as when a provider stops, so the changes of one hour lie all through the others. A call therefore remembers the minutes its steps have made, and passes over a change that is already in one. Without that, a step would stop at the first change of a fifth hour, a few changes on: 2,000 ends over twelve hours took 393 steps, and take three. The saved revision stays before the first change that is left, so nothing rests on what a call remembers.
- Each call forgets. So ends in no order that are spread over more than 40 hours, which is more than ten steps make again, take many calls: 1,000 of them took 13 to 23, and 8,000 took 92 to 176, a call a minute. What is read stays right meanwhile. It takes a Mac that ran for days with very many old connections, and a provider that stops.
- A step uses at most 0.15 seconds of processor time. By the clock it takes longer by as much as the Mac is busy (below).
- A quit or a crash costs the step it met, which leaves nothing: at most those 0.15 seconds of work. The next start goes on from the last whole one.
- A step that fails, as on a full disk, leaves nothing. The call says so, and the calls of the next ten minutes do nothing.
- A call that comes while another is at work does nothing. When store time was set back, the work is due at once.

**What is not made again:**
- *A minute or an hour whose connections were deleted since*, by age or by the size cap. It shows without a mark: its rows count more connections than are stored. It keeps what it counted. The price is that a connection of it which is still open adds no later end or bytes to it; the connection's own row has them. A connection written to such a minute afterwards is not counted there either, or, where as many come as went, takes their place. None is written that late unless the clock was wrong.
- *One past the time it is kept for*, 31 days for a minute and 365 for an hour, measured from `retention_reference`: a connection may be open for longer than that.

**An hour says a kind of place, never a place.** The class comes from the destination's evidence key alone. A name a program only claimed is never in that key, so it never makes a service of an address. A domain that a service shares with its customers says who serves the host and not whose content it is, so it counts as unrecognized (destinations.md §6.4). The first tier binds no host to a connection, so for now an hour says this Mac, unrecognized, not kept or not known, and never a service. An hour keeps the class it was made with until it is made again: a newer knowledge base does not rewrite the year. A class this version does not have (codes 5 to 15), as one a later version wrote, is read as not known: the entry is kept with what it counts, and is counted in the page's `unclassified`, since leaving it out would say that fewer connections were made.

**A far end that is cleared leaves the roll-ups in the same transaction.** The job may have counted a connection at its place while its answer was provisional, under the actor first named. When a revision or a scrub then clears it, its minute and its hour are made again at once, and the place itself goes if nothing else names it. Where some of a minute's connections are gone, nothing tells which of its rows counted the cleared one. Then none of its rows says where any of its connections went any more: they are folded into the destination not kept, and an hour's into the class not kept. The counts stay. In doubt less is kept. A batch settles all it cleared together, so a minute that held many of them is made again once. The exception is an opening at a place the same batch has just let go of: it must read as the first there, so what was cleared before it is settled first. Clearing by program (§15.8) folds all of the actor's own rows of such a minute or hour at once, and leaves it to the job to make those again whose connections are all still stored. Clearing by session does so with the session's own rows, and with no others of the agent's.

A revision to another actor or another session that keeps the far end does the same to a minute or an hour that lost connections. Its rows go on counting the connection under the actor and the session it had, and either may yet turn out to be a browser's, when nothing would tell any more that one of the rows was. So its rows stop saying where, at the revision. A minute that lost none stays as it is until the job makes it again.

**Reading.** `minutes(in:)` and `hours(in:)` are never stale: in the one snapshot they read, what changed since the job last ran is made again and not written. Three things a reader must not mistake:
- *Nothing counted is not nothing happened.* A minute without connections has no entry. `observation(over:)` says whether Sight was looking.
- *The last minutes are not complete.* A connection can reach the store about 30 seconds late (§15.7). `FlowObservation.isComplete(until:)` says whether every run that was looking was read past a time, and is also true where none was: ask first whether there was one. After that only a resync adds to a minute, inside its own gap.
- *A list with nothing in it is not a quiet hour.* When connections are gone, the hours still count them. `missingConnections(in:)` gives the hours that count more than is stored, with how many are missing, and a reader that lists connections says so for them.

**What it costs**, measured with a made-up day of 100,000 connections in 5,760 batches (`SIGHT_MEASURE=flow-jobs`, release build, twice). Almost no two of them share a minute, an app and a place, so this is the most minutes a day can have, one for each connection:

| | Without the jobs | With them |
|---|---|---|
| Written in the day | 2.96 GB | 3.22 and 3.21 GB |
| CPU time in the day | 13.0 s | 15.9 and 16.1 s |
| The database afterwards | 28.5 MB | 36.2 MB |

The longest call took 0.17 seconds. That is for this day's even pace, at which a step only ever touches the latest hours. A step costs more when much changes that was first seen over a whole busy day: with 70,000 connections over twelve hours, 2,000 of which then end at once, each of the three steps used 0.09 to 0.10 seconds of processor time, in every run. How long that holds the writer depends on what else the Mac does. By the clock it was 0.10 to 0.28 seconds in one run, up to 0.47 in one under a much heavier load, and 0.18 to 0.89 in others on the same loaded Mac. So the bound is stated in processor time, which does not show a wait for the disk. With twelve hours to a step it was one step of 0.5 to 1.2 seconds by the clock.

**What a year of hours takes.** An hour has a row for each app, and each session, times the kinds of place it reached, whatever the number of its connections. Nothing bounds that number, and a second provider that sees the same connections doubles it. So a year was made up from two days, every hour of which has other sessions than the one before, the most there can be (`SIGHT_MEASURE=flow-year`, release build):
- *Large*, the heavy day: 10,000 connections an hour for 14 hours, from 40 apps and 60 agent sessions.
- *Ordinary*: 2,700 connections an hour, as was counted on a working Mac, for ten hours. Its 20 apps and 6 sessions are a guess.

Each app and session reaches this Mac and unrecognized places, which is all an hour can tell in the first tier. The second row of each adds five services and bytes, as a tier that binds hosts to connections would.

| Day | Hour rows in a year | They take | A row | The sessions they name | The file, with a year of coverage |
|---|---|---|---|---|---|
| Ordinary | 189,800 | 9.8 MB | 51 bytes | 21,900: 3.8 MB | 27.0 MB |
| Ordinary, five services | 664,300 | 54.3 MB | 81 bytes | 21,900: 3.8 MB | 71.6 MB |
| Large | 1,022,000 | 55.3 MB | 54 bytes | 306,600: 53.7 MB | 122.4 MB |
| Large, five services | 3,577,000 | 299.8 MB | 83 bytes | 306,600: 53.7 MB | 367.1 MB |

Coverage takes 13.3 MB a year for each source that is always looking. A day of the first and of the third kind, put through the store and its jobs connection by connection, leaves as many hour rows as the year is made of.

**What it costs to read.** An hour of minutes (4,166 entries) reads in 10 to 27 ms, a whole day of them in 0.3 to 0.6 seconds, a day of hours in 10 to 36 ms, and what a day lacks in 3 ms. The reads were made with a quarter of an hour still to be counted.

**What holds it.** `FlowRollUpWorldTests` plays 200 made-up stretches of some hours from seeds: late connections, a clock set back, ends, revisions, ended connections taken back, a browser that is named part of the way through, deleted connections, and the job now and then. It compares every minute and hour read, and what is missing, with a second reading of the same rules in plain Swift, with no SQL. 40 more stretches last for months, with the day's deletions in them. `FlowJobTests` cuts the log inside each of a job's transactions, opens each copy, and has the job end where the uninterrupted one did. `FlowJobBusyDayTests` holds what one step does on a busy day by the hours it makes, not by time.

### 15.11 The jobs: what is deleted, and erasing

**What is kept, and for how long:**

| What | Goes |
|---|---|
| A connection | 30 days after its end. One that is open stays, however old it is. One that was open when Sight stopped ends at the next start (§15.9), so its days count from there |
| A minute of the roll-ups | After 31 days, with all its rows |
| An hour of the roll-ups | After 365 days, with all its rows |
| A minute of coverage, a gap | After 365 days |
| A contact | 30 days after its last sighting, and never while a stored connection backs it |
| Where a session worked (its project's path) and the name of the app it was started from | 30 days after the session's end, to reason 3. A project known by its identifier keeps that |
| Where the program of a session is | 31 days after the session's end, to reason 3, and never while a stored connection or minute says where the session connected. Who signed it stays with the session |
| A process, a destination | On the first day on which nothing names it: a process goes with its last connection. Destination 1 never goes |
| A session, a run | A year after its end, once nothing names it, in the next weekly pass (below). The hours that name a session are kept as long. A session inside which another ran goes a week after that one, and so on for each level |
| An actor | In the first weekly pass after nothing names it. None is made before something is a year old |

*Where the times are written.* In one place, `KeptRecord` in `SightCore`, with those of the vitals (§2) and the ten minutes that a browser's places are held in memory (§15.9). `FlowRetention` deletes by them, and the words that Settings will show a person are made from them ([views.md](views.md) §20.2), so the two cannot differ. Each number stands written out in a test of `SightCore`, and the store's `KeptTimesTests` holds that each thing deleted takes that of its own kind, and not of another kind with the same time.

*Why a session's program goes a day later than the rest of what a session says of a person's folders.* By where the program is, a session is found whose app joins the list of browsers (§15.9), and what it stored is then to be cleared. The last that can say where a session connected is a minute, which is kept for 31 days. So the path goes with that, in the day's work right after the minutes. A process can go on after its session ended, and a connection after both: then the path waits for the last of them. What stays after it are the hours, which never name a place.

**Ages are measured from a time that is saved,** `retention_reference`, and not from the clock, which can be wrong. A day's work moves it toward that day's time: never past it, never back, and at most two days on from the later of two times:
- *where it stood;*
- *the latest time that Sight's own runs vouch for* (`FlowRunTimes`). Each run says when it began and how far it was read (`flow_run`), and the runs of a provider are gone through in the order they were begun. One that began four weeks before the day's work or earlier is believed. So is each after it that began at most eight days after the last one believed had been read to. The others are passed over. If the last one believed was read to at most eight days before the day's time, that time itself is vouched for.

The first day's work ever, and the first after an erase, takes the time as it is.

**Whose word that is.** The times of a run and of everything stored under it are the store's own (§7): the Mac's clock, behind the guard, at the moment the run began, and from there on a clock that nobody can set and that counts through sleep. So the time between a run's beginning and its end did pass, and only where the whole of it lies can be wrong. No time that a host, a packet or a program gives is taken for one.
- *A connection has no part in it.* However many a program makes, and whenever, the reference moves as it would have without them. A test lives the same days with connections and without. Where nothing connects at all things can stay longer, since a provider with exact times is read only as far as its latest event (§15.9), and nothing goes earlier for it.
- *A program can stop Sight, or start it.* That makes more runs, each with the right times. At most things stay longer, as after any time off. One that has much to be asked about can hold back how far a run was read, by 15 seconds (§15.9).
- *What can mislead it is the Mac's clock,* and so whatever can set that: an administrator, or the time server the Mac asks. A program that can write to Sight's database file needs no clock to delete from it.

**How old something can get, with a right clock.** Let P be the longest time that Sight was off, counting from the latest of its runs that began four weeks before a day's work or earlier. After that work, the connection stored that ended longest ago ended at most this long before:

| P | At most |
|---|---|
| Eight days or less | 30 days |
| More | 56 days and P |

The second is the four weeks until the runs after the pause vouch for the time, and the 30 days, less the two that a day's work always goes on. Until the next day's work it grows by as long as that takes to come. Everything else in the table above goes at most as much later than it says there. `FlowRunTimesTests` holds this over 400 made-up lives of four years: used daily or every 2 to 60 days, for a day or for weeks at a time, and off for up to 400 days. The oldest came to within 5% of the bound. These were lived through in a store, each forty days of every day and then:

| Sight runs | Oldest after a day's work | And after the fortieth |
|---|---|---|
| Every day | 30 days | 30 days |
| Every 7 days | 30 | 29 |
| Every 10 days | 58 | 51 |
| Every 20 days | 68 | 61 |
| Every 30 days | 58 | 31 |
| Every 45 days | 73 | 46 |
| Every 60 days | 88 | 61 |

- *After a time off* of more than eight days, what is too old goes at two days for each day Sight runs, and all that is left of it once Sight has run for four weeks with no such pause. Off for 20 days or for 1,000, a Mac that then ran it daily had nothing too old left after 14 days. What was stored after the pause went on time.
- *After a clock that was behind,* what the runs said before counts for nothing until the clock has been right for four weeks. Until then things go at two days for each day's work. With daily use nothing stays longer for it. Where Sight runs every third day or less, more gathers until then.
- *Two days a day alone would not do.* After a clock that was behind, nothing would go for as many days as it had been behind, and on a Mac where Sight runs every third day or less things would pile up for good.

Two cases are outside that table, with a right clock too:
- *Where Sight never runs for a quarter of an hour at a time, nothing is ever deleted.* The jobs do nothing before that, since the clock may still be put right (§7). After 200 days of fourteen minutes each the oldest connection was 230 days old. The first run that is long enough does the work, and there it left 30 days.
- *Where one provider takes over from another,* the new one's runs say nothing for their first four weeks. If Sight runs daily or every other day, that changes nothing. If it runs less often, things stay longer until then: the oldest was 38 days old with a run every third day, 46 with one every sixth, 48 with one every eighth, and 49 with pauses of six to eight days in turn.

**What a wrong clock can take.** A clock that is set while Sight runs moves nothing until Sight is next started, but for the first fifteen minutes (§7). At a start:
- *One that is far ahead* takes two days for each day's work done under it, less the days that have passed. So where it is ahead for nine days and then right, a connection goes at most nine days early, or ten on a Mac that is always on: there the last run was read for up to a day after the last day's work, and the two days count from that. Nothing that is stored afterward goes early at all. A test holds this over 1,000 made-up lives with clocks ahead and behind by nine days to eleven years, for 1 to 27 days, and set again meanwhile.
- *One that is ahead of where Sight last read by eight days or less* takes those days at once, and no more after that. From inside, it looks just like a Mac that was off for a week, and those eight days are what lets a Mac that is used once a week keep to its 30 days. One that is set forward by as much again before each start is followed each time, so three such starts can take three weeks.
- *One that has shown four weeks going by,* because it stayed wrong for so long or was set forward again by as much, is believed: nothing else is left to say what the time is. It needs no four weeks to pass: a start with the clock a year ahead, and one within the hour with the clock four weeks further on, took all thirty days. Then everything goes at once that is too old by it. With a clock a year ahead that is every connection that has ended and nearly a year of hourly totals. When it is right again, each day's work deletes the connections that ended before it, until the right time is 30 days before what the clock had shown, or until the history is erased.
- *One that is far ahead at the very first day's work* does the same, since the first takes the time as it is. No job runs while store time may still be corrected (§7), which leaves little room for it.

**The two days are for each day's work that is done,** however often it was cut off and begun again. The write that moves the reference also notes that work was begun: `retained_on` is then the last day done and one second. Work that is begun while that stands moves the reference no further on the clock's word, only on that of the runs. With the clock a year ahead, sixteen starts in five hours, each cut off in the middle of its work, moved it by two days in all.
- *A clock that is far ahead and right in turn takes two days each time it is ahead,* since work is due on any day but the one last done. Fifteen times in nine hours took all thirty days. One that is set to another day before each start, and is never right in between, does the same.
- *The reference is saved before anything is deleted,* and not at the end of the work. The roll-ups go by it as well: they never make a minute again that is past its time (§15.10). If work were cut off before it was saved, they would go by one that is too early.

**What is stored under a wrong clock keeps its wrong time,** and goes by it. Nothing is stamped again by guesswork (§7).
- *Behind,* which a start follows only where Sight has no history (§7), it goes as many days early. Stored with the clock 5 days behind it went after 25 days, 20 behind after 10, and 31 behind in the same day's work.
- *Ahead,* it stays as many days longer: stored with the clock a year ahead, for 395 days.
- *While the clock is behind,* what was stored before stays longer, by as many days as it is behind for, and by up to four weeks more where Sight runs every third day or less (above). After 29 such days of daily use the oldest connection was 59 days old. They then went two days' worth at a time: all that was too old was gone after two weeks of daily use.

**Once in a UTC day** `runJobs(at:)` does the day's work, in the order of the table above: what names a row goes before the row. Before the roll-ups and all of this, once a day too, connections of a browser's programs and of sessions that are a browser's are looked for and cleared (§15.8), so that what a cleared one leaves unnamed goes the same day. A day is due when it is another than the one last done (by `retained_on`), and not only when it is later, so a day done under a wrong clock does not keep the days after it from their work.
- *Everything is counted first.* A connection that is gone is never counted again (§15.10). So nothing is deleted in a call that has not brought the roll-ups up to date, and a connection that changed since is counted before anything first seen in its minute goes.
- *Some at a time.* One transaction deletes up to 2,500 connections, 5,000 rows of the roll-ups or of coverage, or 2,000 of what nothing names. A minute and an hour go whole, so one with more rows than that is one transaction. There are at most ten in a call, those of the roll-ups included, and one call a minute, for as many calls as the day needs. The ten say how long one call may hold the writer between the pipeline's batches, and not how much work a day may have. A day on which little is past its time takes just that many, so one that also clears something, or finds rows that nothing names, ends in the next call.
- *What nothing names is looked for while the writer is free.* Looking for it walks a table. It is done in a snapshot, and what is found is deleted by its key, by a statement that asks again whether anything names it.
- *What is left to do is in the tables.* Which step the day has reached is kept in memory only. After a crash or a quit the day begins again, and finds little of what was done before.
- *A step that fails leaves nothing,* as on a full disk. The call says so, the calls of the next ten minutes do nothing, and then the day goes on from that step. Only the clearing of a browser's programs and sessions is apart: when it fails the call does the rest first and then says so, and it alone waits. Otherwise one that cannot succeed would keep everything past its age in the file.

**Sessions, actors and runs are looked through once a week,** and only when one of them is old enough. Nine of the references to them have no index (§15.5), so SQLite would read whole tables for each row deleted. Instead three statements delete all of them, each reading those tables once, with SQLite's own check of references turned off. Two things make that safe:
- Before the transaction is kept, SQLite checks every table that refers to one of the three (`pragma_foreign_key_check`). If any row would then name nothing, none of it is kept. The number of such rows is logged and stands in `FlowStore.danglingReferences`, and it is tried again a week later. A test reads from the schema which tables those are.
- The check is never turned off on the store's own connection. The transaction has a connection of its own, which is closed at its end, while the store's writer waits. So no error, cancelled task or quit can leave the check off for a later write.

**The size cap is not built.** It has its place in the day's work: after what goes by age, and before what nothing names. How the year's hours count toward it is open. Until it is built the file grows with what is kept, and nothing limits it.

Two things that later pieces have to keep, because the day's work waits until a start's time is settled (§7) and so never comes where Sight never runs for a quarter of an hour at a time:
- *The size cap must not wait for that.* It is the only bound such a Mac has, and it needs no clock.
- *The clearing by program at each start stays* (§15.8). The one that comes once a day waits with the day's work, so on such a Mac the one at the start is the only one.

**What was deleted leaves the files too.** What is deleted is overwritten at once (§15.8). That does not reach the copies SQLite leaves in the unused part of a page when it moves rows: of 4,800 connections deleted from a made-up day, 25 addresses and 21 host names were still in the file. So a compaction (§15.8) is owed once in thirty days, at the end of the first day's work in each thirty counted from 1970, if anything is old enough to have been deleted. It runs ten minutes later and is marked in the file, so neither a quit nor a crash loses it; neither a quit nor the next start waits for it either. While Sight runs each day, no copy stays for longer than 31 days after its connection was deleted.

What is known of the copies between two of them:
- *They are few.* After 21 days of deletions, 3,000 connections a day to addresses in no order, 14 of the 63,000 deleted places were still in the file. With addresses in order it was 2 of 195,000, and one of the two had been there for 53 days.
- *Nothing limits them.* There were more after each day, and nothing but a rebuild takes them out. That is why there is one, though they are few.
- *An incremental vacuum was not measured* as another way. It needs `auto_vacuum`, which these files do not have, and SQLite says that it does not repack pages that are partly filled, which is where the copies are.

**Erasing** (`eraseActivity(at:)`, for Settings) deletes every row of the flow tables in one transaction, but for destination 1 and the one row of `flow_progress`, and then rebuilds the files as a scrub does.
- *It throws only when nothing was erased.* When the tables are empty and the files could not be rebuilt, the result says why. The pages that held the rows then stay in the file until the compaction runs. It stays owed and is tried again (§15.8). What is left needs little room.
- *The pipeline calls it* (`FlowPipeline.erase(by:)`, §15.9), since the run being written goes with the rest: the pipeline holds what arrives meanwhile and opens a new run.
- *One fact about the past is kept: when it was* (`erased_at`, read by `lastErased()`). With the coverage gone, a list of that day would otherwise say of the hours before the erase that Sight was not running, which is false. A reader begins what it covers there. A later erase replaces it, and nothing else does.
- *The next revision is kept as well.* It is a number that only goes up. A reader's cursor and a call of the roll-ups that is at work both go by it, and would pass over a new connection that was given an old number again.
- *No table is forgotten.* Each store erases its own tables: vitals history is `MetricsStore`'s (§6). This erase names its tables in one place, `StoreSQL.eraseFlows`. A test reads every table from the schema and fails when there is one that no erase empties.
- The deleting statement does not write over the pages it frees (`secure_delete = FAST`, on a connection of its own). That would write the whole history once more, into the log, and the compaction leaves none of those pages.

**What it costs.** `FlowRetentionMeasurementTests` makes up a history of 400 days with 100,000 connections a day, and one with 400,000, and takes each step to its end. Two days' connections and one day's minutes are past their time, which is the most a day's work finds. Processor time, bytes written, and the longest transaction or search by the clock:

| Step | A file of 1.1 GB | A file of 4.5 GB |
|---|---|---|
| Connections: 200,000 and 800,000 | 5.2 s, 4.3 GB, 0.18 s | 24 s, 17 GB, 0.49 s |
| A day's minutes | 1.7 s, 1.5 GB, 0.20 s | 11 s, 7.6 GB, 0.45 s |
| Contacts: 38,798 and 155,191 | 0.7 s, 0.5 GB, 0.12 s | 3.3 s, 2.7 GB, 0.23 s |
| Processes: 39,990 and 159,962 | 0.5 s, 0.04 GB, 0.33 s | 2.1 s, 0.4 GB, 2.05 s |
| Hours, coverage, gaps, sessions' details and the search for destinations | under 0.1 s in all | 0.2 s in all |
| Where the programs of sessions were: 200 and 800 | 0.02 s, 0.02 MB, 0.02 s | 0.06 s, 0.02 MB, 0.07 s |
| Once a week: sessions, actors and runs, with the check | 3.0 s, 4 MB, 7.3 s | 17 s, 48 MB, 59 s |
| Once in thirty days: the compaction | 5.3 s, 3.0 GB, 10 s | 24 s, 8.1 GB, 61 s |

- *The Mac was very busy:* its load was between 110 and 265, so the times by the clock are long and differ from run to run. The processor time and the bytes are the steadier figures.
- *Deleting a connection writes about as much as storing it did* (§15.8), since its entries lie all over the indexes. At ten transactions a call and a call a minute, the smaller file's day takes about 16 minutes and the larger one's about an hour.
- *Where the programs of sessions were goes in one statement,* however many are due. All that a year had left, had the step never run: 74,000 sessions in the smaller file took 0.1 seconds of processor time, 28 MB and 0.3 seconds by the clock, and 296,000 in the larger one 0.6 seconds, 112 MB and 4.4 seconds.
- *The week's transaction holds the store's writer, and reads go on.* The pipeline drops nothing meanwhile: what arrives waits in its queue, which has room for 16,384 changes, and is written with the next batches (§15.9). The larger file's 400,000 connections, were they all made in ten hours of the day, are about 660 in those 59 seconds, so some 2,000 changes. What is shown live does not wait. Vitals' rows wait for the writer too, and an erase does. The check finds the rows named in no order, so its connection keeps 32 MB of pages. With SQLite's usual 2 MB the larger file took 35 seconds of processor time and 92 by the clock, and the smaller 3.1 and 8.7.
- *The compaction holds other writes,* for as long as it takes, and the pipeline keeps what arrives meanwhile. A read waited for 0.02 and 0.10 seconds. A quit gives it up while the copy is being made: cut off after half a second and after three, it let the next write go on within 0.03 seconds, and the log was empty. Later a quit waits (§15.8). With a read open all through, the log was still as large as the file, and the last write carried it into the file: 0.4 and 0.7 seconds for 200 MB.
- *Erasing the smaller file* took 2.5 seconds and 3.5 MB of log, and the compaction after it 0.1 seconds, both run by hand with the system's `sqlite3`. With the pages written over it would be 7 seconds and 1.1 GB.

**What holds it.** `FlowRollUpWorldTests` has the day's work done in 40 made-up stretches of months and holds what is left, and every minute and hour read, to the rules in plain Swift. `FlowRetentionTests` and `FlowRetentionWeeklyTests` hold each rule by example, and each reference in the schema; `FlowRetentionSessionPathTests` holds when a session's program loses its path. `FlowRunTimesTests` holds which runs are believed, and over made-up lives how old anything gets and what a wrong clock takes. `FlowRetentionClockTests` lives through such days in a store, and works out each figure given here for a Mac that was off or a clock that was wrong. `FlowRetentionStartTests` does the same for short runs, for many starts under a wrong clock, for work cut off and begun again, and for what is stored under one. `FlowRetentionReferenceTests` holds that nothing stored keeps the reference back, and that it never goes back. `FlowRetentionJobTests` holds when the work is done, and how much of it in a call. `FlowRetentionPlanTests` reads from SQLite's own program that a daily statement walks no large table but those it must. `FlowRetentionCrashTests` cuts the log at 41 points of a day's work and opens each copy, and kills a process six times while it does the jobs (§8). In each the database is whole, no row names nothing, and the next start ends where an uninterrupted one did. `FlowRetentionCompactionTests` and `FlowStoreEraseTests` read the files byte by byte. `FlowCompactionHoldTests` holds what waits for a compaction, and what gives it up, and `FlowCompactionRoomTests` what is done where the disk has no room for one.

### 15.12 The day, told to a page

`StoredDays` (SightExplain) turns a stored day into what every page is made from: a book of the day, and then what the book has gained (`LedgerInputs`, [views.md](views.md) §15.4). It reads the store through `FlowDayReads` (§15.7) and never sees SQL. A page is handed a `DaySource`, which demo mode makes too, so nothing after it knows which day it shows. Nothing in the app makes one yet. Each page has its own, because it goes on from where that page stands.

**What an answer holds** (`DayTelling`): the inputs; the sessions that started in the day, where that can be told (below); what the day's sources can know (`DayCoverage`); why there are no past connections, if there are none (`PastClosed`); and how many connections, runs and gaps could not be read. While that number is not zero, every total is the least there may have been, and a page that would give one as exact has to read it. The number itself can be too high: a connection that could not be read and has changed since is counted twice.

**A day is told in the order of time.** The grouper takes nothing in any other order, and the store gives connections by when they were first seen or when they changed. So:
- *Each connection is told of twice:* as it was first seen, open and with nothing said of what it carried, and then as it stands. An open one that a look only saw again is told of again at each read, though its row stands still.
- *Nothing is told past the moment the day was read through,* which is that of the source furthest behind. An end that lies later waits, and so does everything after the last connection of a part while there are more parts. Until its end can be told, a connection that looks saw open is told of as open, up to the last of those looks that was read.
- *A connection that comes late takes nothing back.* It is first told of with its first sighting, long past as that may be, and its place in the order is its latest moment.

A day that stands still gives the same bursts, the same ledger and the same sums, told at once or in parts of any size. Told minute by minute while the store grows, it gives the same connections and the same sums. A page that was open all along can still have other lines than one that is opened later, and count otherwise by whom and where, since it was told some things before they were known:
- *Who made a connection.* It was told of with nobody known, or by an answer that was not final, and is another's since. The open page has met both and moves the connection from one to the other; the later page never hears of the first. This is ordinary: it is so whenever the facts of a program come late.
- *A connection that came late.* The line it belongs to is closed on the open page, so it has one of its own.
- *Whose signature was read late.* That changes the row of the process and not that of the connection, so the open page goes on saying "not kept" where the later one says that it was a browser's.
- *Whose account a program belongs to, known late.* That too changes the row of the process alone. The open page goes on with the connection as the person's, with the name it came with, until the connection's own row changes. If the connection has ended, that may never be, and the page then keeps the name for as long as its book lasts. The later one has it as another account's from the start.

**When the day begins again.** What a page was told cannot be taken back, so the book ends and another begins from the day's start:

| What happened | Why |
|---|---|
| Midnight, or another time zone; an erase | The day begins at another moment |
| Other names: the registry, or the list of browsers | Everyone may read otherwise. The same names begin nothing |
| Store time was corrected | A run, a gap or a connection has other times than it was told of with |
| The Mac's clock was set, and store time did not follow it | Every time is told by that clock (below). A change of two seconds or less is none |
| Where a connection went was told of, and may not be any more: a browser's place, or the name of a connection that is found to be another account's | It has to go from the page |
| A connection or a gap comes to lie before what was told; one that was told whole has changed | It cannot be told of in order any more |
| A gap that was told of goes on further | Sight stopped just after a late look, before what that look saw was stored. The time until it started again then belongs to the same gap |
| A run or a connection that was told as going on turns out to have been over before the day began | It is not of the day, and would be told as going on for good |

The last one is of the first moments of a day. The store learns of an end after it happened: a run that Sight left without one gets it once the next start opens its own, and what a look found just before midnight can be stored just after it. A page that asks in between is told that it goes on. The day has hardly begun then, or Sight has only just started in it, so there is little to tell again.

On an ordinary day between midnights two of these can happen, and seldom:
- *A place that was told is taken back.* What is known of a program can come late and show that it is a browser's, or may be one's: a renamed copy, or a helper whose own program is known late. (That a connection is found to be another account's can happen only with a source that reads every process, and 1.0 has none.)
- *A connection that was told whole has changed.* When a late answer says who made one connection, another one of that actor's may not have been its first at that place any more, and its row then takes a revision (§15.7). On a day of looks the page is told of no first contact, so nothing it shows has changed. The day is read once more all the same, in parts: to know that nothing changed, a page would have to keep everything it was ever told.

One read tries four times, since the store can change while it is read, and then says that the day could not be read.

**A day is told by the Mac's clock,** as the vitals' charts are (§7). Store time is another one where a start could not follow a correction, and where it carries on after what is stored ahead. `FlowDayFrame.clockAhead` says by how much, from the same snapshot as the rest. `StoredDays` asks the store for the day that began at the person's midnight, and adds the difference, in whole seconds, to every time that it tells (`DayClock`). So today is the day the person sees, and a connection that is open now is open now.
- *One difference for all that is stored.* What was stored while store time was right, before a start that is an hour off, is told an hour off as long as that start runs. And what such a start stored is told by the next difference once Sight has started again. Nothing keeps which rows were stored by which clock.
- *An erase is told by it too,* so "since you erased" has the time at which the person did.

**While the connections must not be read** (§15.8), the day has a book of its own without them. It says when Sight looked and when not, and that its connections were not read, and the page says why. Each ask tries for the connections first, and once the store gives them the day begins again with them. A store that fails to be read once takes nothing from a page: it keeps what it has, and is told that. Where the database did not open at all there is one empty day that says so (`DaySource.notOpened`).

**The sessions going on** are not stored as such: a session has no end in its row while it runs, and also when Sight stopped before it ended. So `DayTelling.sessionsGoingOn(in:)` takes them from the session engine's latest snapshot, and joins each with its row by its root. The row gives its identifiers, which are those of its connections, its name, and when it was first seen, which an earlier start of Sight may have done. The engine gives that it goes on, where it works, its activity and its gaps.
- *All of it is told by the Mac's clock.* The engine's moments are those of the process stream it reads since Sight started. `FlowDayFrame.runsOfThisStart` says which runs were opened since then, and the offset of the latest of them leads from one clock to the other. Until there is one, the stream's clock is the Mac's, and nothing is moved: the run that the last start left without an end had another.
- *Not known is not none.* Without the session service nothing covers them. Before its first look, and while it has stopped observing, they are not reported.
- *None is said only once it was looked for* (`SessionsGoingOn.isNone`), with none left that has no row. How far the engine looked is `SessionSnapshot.observedThrough`, which goes on while no session changes and where there is none. It means that none was found yet. An agent is recognized once the signature of its program was read: a look or a few after it starts, but for one that ran before Sight did it can take minutes, since each look asks for a few signatures only. So no page says that there is none until the provider says when it has read those of all that ran at its start, and `isNone` waits for that. `SessionsGoingOnByTheEngineTests` has it as a known issue.
- *One that has no row yet is counted* (`SessionsGoingOn.notStored`). The pipeline writes a new session some fifteen seconds after it was first seen, and until then nothing says under which identifier. So is one whose row cannot be read, one beyond the 2,000 that are read of a day, and each of them until the store has been read once.
- *An agent of another account on this Mac is told as the person's, for now,* and that is wrong (`../decisions.md` #62 a). The sampling provider sees that account's processes, but the session engine does not say whose account a session's first process runs as. So no page reads these until it does and they are left out here. `SessionsGoingOnByTheEngineTests` has it as a known issue.
- *Those of a browser are named* (`DayTelling.browserSessions`), so that a page can say of a session that where it connected is not kept. They are the day's sessions whose own program is on the browser list, the ones that are over included. One whose program could not be told from a browser is not among them.

**What the store knows and a page is not told:**
- *A fact that its source cannot know.* A record is held to its run's coverage as it is read back (`FlowRun.allows(_:)`), as it was when it was written. A page shows a host's name if it is handed one. So a connection that has one, on a day whose source has no names, is left out and counted among those that could not be read.
- *Whether this was the first contact, where the source has no names.* The store then knows that an address is new, and a service that moves to another of its addresses is not.
- *Where a browser connected, though the store has it still.* A connection is stored by what was known then. If the program that makes it a browser's joins the list later, or has its signature read later, the store clears the place with the next list, at its next start or within a day (§15.8). A page does not wait for that. What the list in its names would have cleared (`BrowserList.clearsFarEnd(of:)`) is read as if it were gone, before anything is made of it, and so is what only may be a browser's. What an agent's session does is the agent's, a browser that it starts included, and is told with its place. Three things remain, the first two until the store has cleared them:
  - a page that is open and was told the place keeps it until the connection's own row changes, and a signature that is read late changes only that of the process;
  - a copy of a browser's program whose signature was never read is found by the store alone, by another process at the same path whose signature was;
  - a browser that a process became after it had connected as another program is found by no clearing (§15.8), so its place is told until the connection's record goes by its age.
- *That Sight was not running, where a run says that it was.* The store has one word, `notRunning`, for the time between two runs and for a look that came late inside one, as after a night's sleep. It is told only where no run of any source goes through the gap. In any other case the reason is not known, and so it is while a run of the day cannot be read. *It is still told wrongly of one time:* from the last look of a run, or from its start where it never looked, until Sight quit or crashed. The store knows a run only as far as it was read, and the next start counts all the time since then as not running (§15.9). For most runs that is a few seconds. It is long where a source stopped answering, or never did.
- *The name that came with another account's connection.* It is told with its address and no site name (`../decisions.md` #62 a), whatever the row holds: a name tied to the address, one the program gave, and any for a port of this Mac are left out before anything is made of it.

**What is worked out as it is told:**
- *Until when a connection was open.* A source that looks last saw it at its latest look. One that is told of each connection would have been told of its end until a gap began, so one that ended inside a gap was open until then. Gaps that follow each other without a break are one time.
- *A far end that is not kept* reads as a browser's only where the program it is told for is known to be a listed browser (`BrowserList.isKnownBrowser(_:)`); what an agent's session does is always told for the agent. Of a session whose own program is on the list, it reads as that of a session Sight treats as a browser (`BrowserList.standing(of:)`), so that a page can say that Sight doesn't keep it and never that it couldn't. For any other it is only not kept. So it is for a web view in another app: a listed program connects for it, but the app is no browser. A page lists no address for a program that has a browser's connection, and would leave out the app's own servers with it.
- *When a session started* (`SessionBeginnings`). A source that is told of every start says itself which ones it saw. One that looks finds the session's first process at one look, and knows it for an agent at the next, once its signature was read. (By a rule of its path alone it would be known at the first look. No rule of today's registry is one.) So it first sees every session some seconds late. When that process began is the kernel's word, and the store has it in the session's key. It is told as the start of the session where three things hold, and of any other session no start is told:
  1. The process began in the day, and after Sight began to read the source that found the session.
  2. The session was found before the wait for a signature was over: the fifteen seconds a connection is held for the same reason (`FlowPipeline.signatureWait`, §15.9). They count from the start of the process, or from the end of a gap in the processes that the start lies in. A gap counts only if a look came before it. After a slow start the first look can come late, and what ran in the time up to it may have run anything. The store can't tell that from a run that starts at a look the sampler had made already and whose next one is late: what began in between can then go untold.
  3. By the clock, the process did not begin after the session was found, or not by more than the clocks may differ (below). Where the Mac's clock was set in between, nobody can say when that was.

  - *What it costs.* A process that runs something else for less than fifteen seconds and then becomes the agent, as a script can, is told by its own start, up to about fifteen seconds early. A page that shows minutes then shows another one only where the minute changed in between. Such a start is not said to the second, and each start has whether it may be (`SessionStart.isToTheSecond`). Two places would do so today, and neither has a live day yet: Activity's line, which counts seconds in its first minute ("12 seconds ago") and is to say "Just now" there of such a start, and its table at 4×, which shows the time with its seconds. And a shell that began in a gap and became the agent in the same gap, or just after it, is told by the shell's start, which can be as long ago as the gap is.
  - *Two clocks.* The start is by the Mac's clock, and the looks are by the provider's, which nothing steers while Sight runs (§7). The first two limits are drawn in by the two seconds that the day's clock takes for no difference, so up to there a start can only go untold. The third is let out by as much, which lets no wrong start through: on clocks that differ by no more, no process truly began after it was found. Where the clocks came apart by more, it matters which is ahead. If it is the looks', more starts go untold. If it is the Mac's, a process that ran something else for longer passes too, by as many seconds as go beyond the two, and once it is some 7 to 12 seconds ahead, ordinary starts go untold as well. **Verify** on the test Mac how fast the two part, over some days without a restart of Sight.
- *Names.* An agent has the name the registry in use gives it, or else the one stored with it. A service is found by a name that is tied to the address, never by one that the program only gave.
- *Whose processes it covers.* The sampling provider sees the connections of the person's own processes and of no others, though it sees that the others run, and the page says so over its list. Every answer has it from the scope of the sources being read, also with nothing read yet and while the connections must not be read. `LedgerInputs` has no default for it, so a source that forgets it does not build.
- *Whose account it is* (`FlowRecord.account(in:)`). A connection is another account's only where the row of its program says so (§15.3) and its run covers every process. A source that reads the person's own processes alone has no connection of anybody else's: a process that has another owner by now, as `sudo` can give it, was the person's when its connection was read. So on a day of the sampling provider, which is every day of 1.0, each connection is told as the person's. "The person's" always means "or one that Sight cannot tell from it", macOS's included. What this cannot tell:
  - Whatever another person runs with `sudo`, an agent or any other program, is told as the person's, since it runs as root and no provider says whose login that belongs to.
  - So is whatever another person, or an agent of theirs, starts as the person: it runs under the person's account.
  - So is whatever runs under a login with a user ID below 501, since Sight takes such a number for one of macOS's own (`AccountKind.firstLoginUserID`). An administrator can give a login a number that low, and Guest's may be one: **Verify** on the test Mac.
  - The other way round, whatever the person, or an agent of theirs, starts as another person's login is told as that account's, an agent itself included. The rules for a verdict take a program for the person's where the session around it is (policy-engine §2). The row of a session does not say whose the session is, so the telling cannot.
- *For 1.1, whose filter reads every process:* nothing takes a site name out before another account's connection is written, and #62 a asks that it be recorded without one. In 1.0 no connection has a name. It has to be done with the first source that has them, and so has a column that says whose a session is. Neither takes a name from a page that was told of a connection before its account was known (above). That cannot happen in 1.0 either.
- *How sure the actor is.* It is weakened to "incomplete" where the answer was provisional, came after a wait, lay in a gap of the processes, or may have lost a session.

**What holds it.** `StoredDaysPropertyTests` makes up days from seeds, with crashes, held-up starts and late looks. It tells each in seven ways and compares bursts, ledger, sums and the stretches of looks, and holds that every answer goes on in order and says no more than was read. Its days have no late connection, no late answer and no signature that comes late. `StoredDaysTests` has each cause of a new book alone, and what does not begin one, and `StoredDaysTakenBackTests` what is told of a connection whose row no longer agrees with what was told. `StoredDaysOverBeforeTests` has runs, connections and a gap from before midnight whose end the store learns of after it. `StoredDaysClosedTests` has the store closed before a read, between two parts and after one. `StoredConnectionTests` has what is told of one connection and which are refused, `StoredConnectionAccountTests` what is told of another account's, and `DayPartsTests` the coverage, the gaps and the names. `SessionBeginningsTests` has which sessions are told to have started, at each limit, on clocks that agree and on clocks that came apart, and `FlowLimitsTests`, in `SightFlows`, that the wait there is the one a connection is held for. `StoredDayStartTests`, in `SightStore`, has a first look that comes long after the start of Sight. `StoredDaysClockTests` tells a day that is stored an hour off and compares it with the same day stored right. `SessionsGoingOnTests` joins a made-up snapshot with the day's rows, on clocks that differ, and `SessionsGoingOnByTheEngineTests` one that the session engine gives. `StoredDayClockTests`, in `SightStore`, has a start whose pipeline opened too late for the correction, around midnight, and what is told before a start has a run: a session, and the looks of the evening before. `StoredDayBrowserTests`, there too, stores connections with their places and then has them turn out a browser's, in each way there is, before the store clears them and after. `StoredDayAccountTests`, beside it, stores what a source of every process and one of the person's own say of the same program, for each account it can have, and an account that is known late.

`SampleDayToldTests`, in `SightStore`, lives demo mode's sample day through the pipeline and a real file, with Sight off from 03:25 to 07:41, and compares what a page is then told with what demo mode says of the same day for a Mac with the sampling provider alone: each connection, the gap and the stretches, the Activity page's lines at each depth, the Network page's rows by place and by program with its sentences, Glance's figures, and the sessions that started, each found at the second look after its first process began. All of it is the same but for one thing: demo mode states that a program may be an agent, and a stored connection says only which program made it.

## 16. What the person said a program is

Migration `answers-1` (M2-28) adds two tables to the same file, after `flows-1`: `program_answer`, the person's answers about programs ([actors-and-agents.md](actors-and-agents.md) §5), and `program_answer_debt`, the mark that says a clean-up is owed after one that is gone (below). `ProgramAnswerStore` is their only reader and writer, and is reached through `PersonsAnswers` (actors-and-agents §5). Nothing in the app calls it yet. The tables and every statement that names one are in `StoreSQL+Answers.swift`; `schema-after-answers-1.sql` is the snapshot. In `program_answer`:

| Column | Holds |
|---|---|
| `team_id`, `signing_id` | The program: who signed it, and under which identifier. Together they are the key (`answer_key`), compared byte for byte, so a program has one answer |
| `said` | 0 just an app, 1 an agent, 2 a bot: the codes of `actor.kind` (§15.3), so that a number means one thing in the whole database |
| `said_at` | When, in Unix seconds, by the Mac's own clock. It is not store time (§7): nothing is measured from it, and nothing is deleted by it |
| `build` | The number of the build of Sight that wrote it, so that a later version can tell which rules let the answer in |

**That is all there is.** No path, no name, no bundle, no argument, no evidence, and no count of how often the program ran. "Ask me later" is no answer and leaves nothing, and neither does an answer about a program with no signature to keep it by.

**Only a checked signature gets in.** `keep(_:for:)` and `takeBack(_:)` take a `ProgramSignature`, which is made from a process whose signature was checked and is anchored to Apple, with a team, and whose program is no listed interpreter (actors-and-agents §5). Three things stand behind that:

- The table takes exactly the texts such a signature can hold, whoever writes the row: ten upper-case letters and digits, and 1 to 256 letters, digits, points, hyphens and underscores. So a path, a name with a space or a pattern is refused by the CHECK `answer_team` or `answer_identifier`. `GLOB` reads a text only up to its first NUL byte, so each CHECK also refuses that byte: without it, `com.example`, a NUL and a path would pass. A test compares the table with the type, on every byte there is, first, in the middle and last.
- A row that is read is made a signature again by the type's own rules. One they refuse is not used. It is counted in the log and stays, since a later version may know what it is.
- `ProgramSignature` has one initializer for stored text, which cannot know whether a program ever ran with it. `Scripts/check-imports.swift` allows its use in this store and in tests, and nowhere else.

**Limits.** 256 programs may have an answer, and 64 of them may be called an agent or a bot (`AnswerLimits`), which is the policy's room for agents no registry lists. They are counted in the transaction that writes, so answers given at once cannot pass them. One over a limit is refused, and nothing changes; a program that has an answer can always be given another, but "Just an app" cannot become a sixty-fifth agent.

**What the caller is told** (`AnswerRefusal`): too many answers, too many agents and bots, not written, not read, not open. Answers that cannot be read are an error and never an empty list, so that "nothing was said" and "nobody knows what was said" stay apart.

**Nothing else reaches the tables.** An answer is a setting and no activity, so no age and no size cap deletes it. It has no reference to another table and none has one to it. `Scripts/check-imports.swift` lets no other file of the store's package name either table, in any case, and none but the store's own run one of the statements by its name; the migrations may run the one that makes the tables. The script reads text, so it stops a slip and not somebody who hides the name, as an escape inside it would. Tests hold what it is for: the vitals' retention and erase, the clearing of a browser and a compaction leave every answer.

**Taking one back, changing one, and erasing them all** (`takeBack(_:)`, `keep(_:for:)`, `eraseAll()`) delete rows, and a deleted row can leave copies of itself behind: in the log, and, as §15.8 says of rows that move, in the unused part of a page. To change an answer is to take the earlier one back: its row is deleted and a new one written, since a copy of it would hold what the person no longer says. A first answer about a program deletes nothing. Whatever deletes an answer owes a clean-up:

1. *The mark.* The transaction that deletes also puts the one row into `program_answer_debt`. The two are kept or lost together, so there is no moment at which an answer is gone, a copy may be left, and nothing says so.
2. *The clean-up.* The store empties `program_answer` and writes the same rows into it again, in one transaction. Emptying it overwrites every page it had, unused parts included (`secure_delete`), and the new pages hold only answers that are kept. There are at most 256.
3. *The log* is emptied into the file (`wal_checkpoint(TRUNCATE)`).
4. Only then is the mark taken away.

**The clean-up depends on `secure_delete=ON`** (§6), and nobody may change one without the other. Step 2 overwrites nothing by itself: the setting does it, on the pages that become free. With the system's own setting (`FAST`) those keep what they held, and the clean-up would take the mark away with copies still in the file. The tests of the erase and of the random changes fail then. The rebuild of §15.8 is not part of it.

It runs right after the deletion, in a task of its own, so a caller that is cancelled does not stop it. When it cannot finish, because the disk is full, another process is reading the file or Sight is killed, the mark stays. The next write of an answer pays, and so does the next opening of the database, before anything is read or written. Nothing tries again on a timer. A take-back or a change whose clean-up failed was still made, so its caller is told of no error; Sight's own log says it. `eraseAll()` returns it: `done`, `notOwed` where there was nothing to erase or clean, or `failed` with the reason. The table is empty in each case.

*Why a row, and not the mark of §15.8.* `PRAGMA user_version` asks for the whole file to be rebuilt, which would write a year of history again for one answer, and whoever pays one debt would strike out the other's. A column would have nowhere to stand: the row to mark is the one that is deleted.

*Measured* with 14,400 random steps on answers about 300 made-up programs, half of them with the clean-up and half with the deletion alone, the log emptied after both (`SIGHT_MEASURE=answers`; the system's SQLite, 3.54):

| | Deletion alone | With the clean-up |
|---|---|---|
| Answers taken back, and changed | 2,442 and 1,213 | 2,442 and 1,213 |
| Left a copy of the row that went | 3 | 0 |
| After it, the files had a copy of some answer that was gone | 277 | 0 |
| Median time, on a busy Mac | 1.6 ms | 2.6 ms |

A copy that was written over in part counts as one. Of an answer that is kept there can be a second copy, with the clean-up too (after 27 of the 3,655); it goes when that answer does.

*Another that has the file open* marks its own answers by the same row. So step 4 goes by the rule of §15.8: where anybody else has changed the file since the clean-up began, the mark stays, and the clean-up counts as failed because the file is in use.

What §15.8 says of SSDs and backups holds here too.

**This store changes what is kept, not what runs.** "Delete everything" in Settings (E5) erases the answers with the vitals and the connections, all or none, which needs one transaction over the three that is not built yet; it marks this clean-up too. After it, `AnsweredSessions` must let go of the answers it uses (`readAgain()` finds none), or the next change would put the erased ones back in use.

**An older Sight** does not know `answers-1`, refuses the whole file as a newer one and leaves it as it was (§11). It then shows no history at all, and recognizes programs by the registry alone. The newer version finds everything again.

## 17. One copy records

Two copies of Sight that both looked would store every connection twice, and everything above goes by one writer. macOS does not keep a person from opening a second copy, as one still on its disk image beside the one in Applications. So each copy says that it is open before it opens the database (`OpenCopy(beside:)`), and only the first may record (`mayRecord`). The app is to open no database in any other, look at nothing for one, and say so. Nothing in the app calls this yet.

- **How.** Two locks on `Sight.lock`, a file beside the database that is always empty. The copy that records has the first byte for itself alone. Every copy that is open has the second byte, together with the others, so each can ask whether there is another (`isAnotherOpen`), as an uninstall does. Asking takes nothing.
- **A crash leaves nothing behind.** The system gives the locks back when the file is closed, and so when the copy ends in any way. The file itself stays, and says nothing. A program that Sight starts does not get it, or it would keep the locks after a quit.
- **A file that is deleted while a copy opens it,** as an uninstall may do, would leave a copy with the locks of a file that nobody finds any more: the next copy would make a new one, and both would record. So once a copy has its locks it looks whether the file it opened is still the one at the path (`fstat(2)` and `lstat(2)`, the device and the number). If not, it lets go and opens the file again, five times at the most. This holds only while the file is deleted by nobody but a copy that still has its lock: were the lock given back first and the file deleted after, a copy that opened in between would have found its file in place, and lost it then (two copies recorded in 2,338 of 10,000 rounds timed to collide, on 24 December 2026).
- **A copy that came second stays that,** also when the first has ended. It has to be opened again to record. So no copy begins to record in the middle of its life, with its pages already drawn and in an order that no test holds.
- **Where the file cannot be made, opened or locked**, or is deleted each of the five times, it is not known whether another copy records. That reads as a database that could not be opened (`StoreError.cannotOpen`).
- **Which locks.** The ones that belong to the opened file and not to the process (`F_OFD_SETLK`, fcntl(2)). A lock of the older kind is lost when anything in the process closes the file. `flock(2)` locks the whole file, so it would take two files.
- **What it does not do.** It holds only copies that ask: an older version that does not know of it, or another program that opens the database, is not kept from anything. Each account of the Mac has its own database and its own file.

## 18. The files, and deleting them

For an uninstall that deletes what Sight recorded, and at the end for one that keeps it (M6-03). `StoreFiles` holds the list of every file that the store makes, and deletes them. Nothing in the app calls any of it yet.

**The list,** in the data folder:

| Name | What it is | When it is there |
|---|---|---|
| `Sight.sqlite` | The database | From the first start on |
| `Sight.sqlite-wal`, `Sight.sqlite-shm` | Its log, and the memory its connections share | As above, also after a quit (§8) |
| `Sight.sqlite-journal` | The journal that SQLite writes while a new file has no log yet | For a moment at the first start, and after it only if Sight died in that moment |
| `Sight check copy`, a folder with `copy for checking.sqlite` and the same three beside it | The copy that is checked (§11) | During a start, and after it only if Sight died in the check |
| `Sight.lock` | An empty file whose locks say which copies of Sight are open over the database (§17) | From the first start on, in a version that looks for another copy that is open |

- **A later version may add a name and never takes one off:** somebody can still have the file. A test holds the names as they stand here.
- **Whatever else of Sight comes to write into the data folder belongs on it too.** Otherwise an uninstall leaves that file, and says of it that Sight didn't make it.
- The copy that a rebuild makes is not on it: it is in the user's temporary folder, under no name (§15.8).
- `StoreFilesTests` fills the three stores, erases them and rebuilds the file, and looks at the folder as each statement of the writer begins, during a rebuild and during a check. Every file it finds is on the list.
- Nothing else in the store deletes a file, but for the check, which takes its own copy away. A test reads the sources for it.

**Deleting** (`StoreFiles.delete()`), once the database is closed or where it never opened. One that is still being opened is neither, and makes files as it goes: the caller waits for the opening to end and then closes it.

1. A link is looked for (below). Where there is one, nothing is deleted.
2. `Sight.sqlite` goes. Where it can't, nothing else is tried, and the record is whole.
3. The other files go. One that can't doesn't keep the rest.
4. Every name is looked for again. "Deleted" is said only of what is seen to be gone, so a file that another copy of Sight has made meanwhile is a failure.
5. `Sight.lock` goes, the last of the files. The copy that uninstalls holds its locks until it has ended, so one that is opened before this step sees that, records nothing and makes no new database. Where an earlier step failed the file stays, since Sight is still open. A link in its place goes as a link, since Sight never opens the lock through one.
6. The folder goes if it is empty. Only names on the list are ever deleted, so somebody else's file stays, and the folder with it. Where the folder stays, what stands there by then is looked at once more: a file of the list is a failure, and another's is somebody else's. An empty folder that can't be removed is no failure.

It needs no free room and no database that opens, and a caller that is cancelled does not cut it off.

**Before "deleted" is said, the disk is asked to write it out,** for each folder in which something went: with `F_FULLFSYNC`, and with `fsync` where that is refused (fcntl(2), fsync(2)). It is a request and no promise. The manual pages say what the two do for a file and nothing of a folder, and some disks are known to ignore the first. So a Mac that loses its power right after "deleted" could still have files back. A refusal changes no answer, since the files are gone for everything that looks.

**Cut off anywhere,** it leaves the whole record or none that a start would show. This speaks of a crash or a quit: after a loss of power a disk may have kept the steps in another order. After step 2 the log is still there and can hold recent rows. The next start makes a new, empty file, and SQLite deletes a log that stands beside an empty database before anything is read. Tested for every step: the folder as it was then is opened as a start opens it, and the old text is in none of its files. The start does not delete such a log by itself: another Sight could have made the database and its log in the same moment, and only SQLite's locks can tell.

**Links.** The store works through a link, so where the data folder or a file of the record is one, the data lies where it leads. Deleting the link would leave the data there, and what else lies there nobody here can know. So `link()` says which of the two it is, and `delete()` refuses. A link further up, as for a home folder on another disk, does not matter: what is deleted is the record itself. Where that disk is away, the folder that the data folder lies in can't be opened. Then no file is seen to be gone, and the answer is `failed`. `isWithinReach()` tells that beforehand, so that nobody is offered a deletion that can't work. "Nothing there" counts as deleted only in a folder that can be seen. In the place of the check's folder a link is deleted as a link, since a check never works through one.

- *No path is followed twice.* The folder that the data folder lies in is opened once by its path. The data folder is opened from there by its name, not through a link, and everything in it is looked at and deleted by name too, as is the folder itself at the end (`HeldFolder`). A path that is swapped for a link meanwhile leads nowhere else.
- *`link()` may be asked while the store is at work,* and is, before an uninstall begins. It opens the two folders and none of the files: a process that closes any descriptor of a file loses all its locks on that file, and SQLite's are among them.

**Closing** (`SightDatabase.close()`) says whether every connection is closed, since the files may be deleted only then. It waits for what is under way, a rebuild of the file too (§6). A connection with a statement that nobody let go of can't be closed. After that the answer stays "no", however often it is asked: the library's own second call finds nothing left to close and reports no error, though a reader is still open.

So before a record is deleted, the store is told of a quit that asks for no rebuild (`prepareToQuit(rebuilding: false)`, §15.8). A rebuild under way is then given up while it still can be, and `close()` does not wait for it. A clearing by the browsers' list is not given up: `close()` waits for it as every quit does, which with a long history is minutes (§15.9).

The erase and the weekly deletion write on a connection of their own (`writeUnchecked`, §15.11), which opens the file by its path and would make it again. So each looks once more whether the database has closed when it holds the writer, for which `close()` waits. Whether that connection itself was closed is not part of the answer: it could stay open only through a statement that a mistake of our own held on to.

**A record that is kept** can still hold a copy of something that was deleted, and after an uninstall no start may follow that clears it. So the store answers one question for all of it, `FlowStore.isClearingOwed()`, and does all of it in one call, `finishClearing()`:

| What can be owed | Where that is known | What pays it |
|---|---|---|
| The files are to be rebuilt without something that was cleared | The mark in the file (§15.8), whoever left it there. One for age alone does not count | A compaction |
| An answer that is gone is to be cleaned out | A mark of its own (§16) | The clean-up after an answer |
| Where a browser connected is still to be cleared, by a clearing that is under way or failed | Only in the store that is open: every start clears by the whole list again, so the file has no mark for it | The clearing by the list that was named last |
| Where a browser connected is still to be cleared, and nobody has found it yet, as with a renamed copy whose signature was read only later | Nowhere, so the question looks for it as the daily search does (§15.8) | What the daily search does, which is to clear what it finds |

- *"Nothing is owed" is said only where the store has looked.* Before the browsers are named, once the database is closed, or where a mark or the programs can't be read, the answer is that something may be.
- *What it looks for has the limits of the daily search* (§15.8, "What clearing by program cannot find"). After an uninstall nothing goes by its age any more, so what the search can't find stays for as long as the file does. Nor does it find what another copy of Sight stored by another list of browsers, which is not kept from the file (§17).
- *It takes as long as that search,* with a long history some seconds, each time it is asked. It only reads: the writer is free, and the pages go on.
- *Ask once the app's own erase is over.* The question waits for an erase that has the writer or waits for it, since that has deleted nothing yet for anybody who reads. So it also waits for a rebuild for age alone. An erase that was called for and has not come to the writer yet it can't see: the pipeline first ends its reading, and the store knows nothing of that. It does not refuse to answer then, and "nothing" is true at that moment, but no word about the erase.
- *Where it already knows of something it answers at once.*
- *What comes to be owed while the call is at work is not part of its answer.* A connection can turn out to be a browser's at any moment. So whoever stops Sight afterwards asks once more, after the last writes and before the database is closed.
- *A cancel ends the waiting, soon, and not the work.* The answer is then `false`. A clearing goes on, and so does the rebuild, since the tables are clear by then and only it clears the files; what does not get done stays owed. After a quit was announced, `finishClearing()` rebuilds only if that quit asked for it.
- *A clearing that is tried again belongs to the closing that is there* (`FarEndGate.tryAgain()`). With one of its own it could fail after the pipeline's try was through, and nobody would open the reads again.
- *What the call found itself and could not clear, the daily work tries again* at its next call, though its own search was done that day. The reads are shut until then.
- *The two can search at once.* The one that finds nothing opens the reads only where they were shut when it began, and not what the other has shut since.
- *Another that has the file open can clear something at any moment,* and end before it has rebuilt the files. §17 is there so that there is none, and holds only copies that ask. Its marks are seen whenever they were set, also while this store rebuilds or cleans up (§15.8), and `finishClearing()` pays them. What is left open:
  - *What it clears after an answer is not in that answer,* as with what comes to be owed here. The next question sees it. While it writes, the question waits for it for ten seconds, and then says that something may be owed.
  - *One that writes again and again* can keep a mark from being set back. The files are then rebuilt at every try, and the question goes on saying that something may be owed.
  - *What a program deletes that sets no mark,* as a tool for databases, nobody can know of. The question says "nothing" then.

`OwedClearingTests`, `OwedSearchTests`, `AnotherOpenerTests` and `FarEndGateTests` hold these.

**What it does not do.** What is deleted inside the file is overwritten (§15.8); a file that is deleted is not, and FileVault is what protects what the disk still holds. A backup, and a copy, a second hard link or a moved file that somebody made of the record, are theirs and stay.
