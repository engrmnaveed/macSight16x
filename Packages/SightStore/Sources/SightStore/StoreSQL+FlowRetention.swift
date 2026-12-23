// SPDX-License-Identifier: Apache-2.0

/// What deletes the flow tables' rows once they are past the time they are kept for, and what erases them all
/// (store.md §15.11).
///
/// An age's cut is a time: what is older goes. A row that another still names is never deleted, and each statement that
/// deletes one asks for itself, whoever found the row.
extension StoreSQL {
    // MARK: - The day's work

    static let retentionDay = "SELECT retained_on FROM flow_progress"

    static let retentionBegin = "UPDATE flow_progress SET retention_reference = :reference"

    static let retentionEnd = "UPDATE flow_progress SET retained_on = :day"

    /// The latest reference by which nothing that is stored is past its time, NULL where nothing ever will be, and the
    /// newest connection. It is asked only when the reference is more than two days behind.
    ///
    /// A contact of a connection that is still open has no part in it: it stays, however old its last sighting is.
    static let retentionFree = """
    SELECT (SELECT max(first_seen) FROM flow) AS newest, min(until) AS free FROM (
      SELECT (SELECT first_seen FROM flow INDEXED BY flow_first_seen WHERE end_time IS NOT NULL
        ORDER BY first_seen LIMIT 1) + :month AS until
      UNION ALL SELECT (SELECT minute FROM flow_minute INDEXED BY flow_minute_key ORDER BY minute LIMIT 1) + :minutes
      UNION ALL SELECT (SELECT hour FROM flow_hour INDEXED BY flow_hour_key ORDER BY hour LIMIT 1) + :year
      UNION ALL SELECT min((SELECT min(minute) FROM flow_coverage WHERE run = flow_run.id)) + :year FROM flow_run
      UNION ALL SELECT min(ended) + :year FROM flow_run
      UNION ALL SELECT min(finish) + :year FROM flow_gap
      UNION ALL SELECT min(end_found_gone) + :year FROM session
      UNION ALL SELECT min(end_found_gone) + :month FROM session
        WHERE project_path IS NOT NULL OR host_name IS NOT NULL
      UNION ALL SELECT min(last_seen) + :month FROM contact WHERE (actor, destination) NOT IN (
        SELECT actor, destination FROM flow INDEXED BY flow_open_connection
        WHERE end_time IS NULL AND destination IS NOT NULL))
    """

    // MARK: - By age

    /// Connections that ended before the cut, never one that is open, and never one the roll-ups have yet to count.
    static let expiredFlows = """
    DELETE FROM flow WHERE id IN (SELECT id FROM flow INDEXED BY flow_first_seen
      WHERE first_seen < :cut AND end_time < :cut AND rev <= :through ORDER BY first_seen LIMIT :limit)
    """

    /// Minutes before the cut, the oldest first, each with all of its rows: one that is larger than the limit too.
    static let expiredMinutes = """
    DELETE FROM flow_minute WHERE minute < :cut AND minute < max(
      (SELECT minute + 60 FROM flow_minute INDEXED BY flow_minute_key ORDER BY minute LIMIT 1),
      ifnull((SELECT minute FROM flow_minute INDEXED BY flow_minute_key WHERE minute < :cut
        ORDER BY minute LIMIT 1 OFFSET :limit), :cut))
    """

    static let expiredMinutesLeft = "SELECT EXISTS (SELECT 1 FROM flow_minute WHERE minute < :cut)"

    /// The same for hours.
    static let expiredHours = """
    DELETE FROM flow_hour WHERE hour < :cut AND hour < max(
      (SELECT hour + 3600 FROM flow_hour INDEXED BY flow_hour_key ORDER BY hour LIMIT 1),
      ifnull((SELECT hour FROM flow_hour INDEXED BY flow_hour_key WHERE hour < :cut
        ORDER BY hour LIMIT 1 OFFSET :limit), :cut))
    """

    static let expiredHoursLeft = "SELECT EXISTS (SELECT 1 FROM flow_hour WHERE hour < :cut)"

    /// Minutes of coverage before the cut, found through the runs that had begun by then.
    static let expiredCoverage = """
    DELETE FROM flow_coverage WHERE (run, minute) IN (
      SELECT flow_coverage.run, flow_coverage.minute FROM flow_run CROSS JOIN flow_coverage
        ON flow_coverage.run = flow_run.id
      WHERE flow_run.started < :cut AND flow_coverage.minute < :cut LIMIT :limit)
    """

    static let expiredGaps = "DELETE FROM flow_gap WHERE finish < :cut"

    /// Clears where a session worked and the app it was started from, once it ended before the cut (reason 3). A
    /// project known by its identifier keeps that.
    static let expiredSessionDetails = """
    UPDATE session SET
      project_unknown = CASE WHEN project_path IS NOT NULL AND project_uuid IS NULL THEN 3 ELSE project_unknown END,
      project_path = NULL, project_path_truncated = 0,
      host_unknown = CASE WHEN host_name IS NOT NULL THEN 3 ELSE host_unknown END, host_name = NULL
    WHERE end_found_gone < :cut AND (project_path IS NOT NULL OR host_name IS NOT NULL)
    """

    /// Whether a run began before the cut. Every connection that has gone by its age was seen under such a run, and a
    /// run is kept for a year.
    static let expiredAny = "SELECT EXISTS (SELECT 1 FROM flow_run WHERE started < :cut)"

    // MARK: - Contacts, processes and destinations

    /// Contacts not seen since the cut that no stored connection backs, in their order, after one of them. A contact's
    /// last sighting is never before its connections were first seen, so one that backs it was first seen before the
    /// cut too, and few such are left by then.
    static let expiredContactsFind = """
    SELECT actor, destination FROM contact
    WHERE (actor, destination) > (:actor, :destination) AND last_seen < :cut
      AND NOT EXISTS (SELECT 1 FROM flow INDEXED BY flow_destination_first_seen
        WHERE flow.destination = contact.destination AND flow.first_seen < :cut AND flow.actor = contact.actor)
    ORDER BY actor, destination LIMIT :limit
    """

    static let expiredContactDelete = """
    DELETE FROM contact WHERE actor = :actor AND destination = :destination AND last_seen < :cut
      AND NOT EXISTS (SELECT 1 FROM flow INDEXED BY flow_destination_first_seen
        WHERE flow.destination = contact.destination AND flow.first_seen < :cut AND flow.actor = contact.actor)
    """

    static let unnamedProcessesFind = """
    SELECT id FROM process WHERE id > :after AND NOT EXISTS (SELECT 1 FROM flow WHERE flow.process = process.id)
    ORDER BY id LIMIT :limit
    """

    static let unnamedProcessDelete = """
    DELETE FROM process WHERE id = :id AND NOT EXISTS (SELECT 1 FROM flow WHERE flow.process = process.id)
    """

    /// Never destination 1, which stands for what is not kept.
    static let unnamedDestinationsFind = """
    SELECT id FROM destination WHERE id > max(:after, 1)
      AND NOT EXISTS (SELECT 1 FROM contact WHERE contact.destination = destination.id)
      AND NOT EXISTS (SELECT 1 FROM flow WHERE flow.destination = destination.id)
      AND NOT EXISTS (SELECT 1 FROM flow_minute WHERE flow_minute.destination = destination.id)
    ORDER BY id LIMIT :limit
    """

    // MARK: - Sessions, actors and runs

    /// Whether anything is old enough to be looked for at all.
    static let unnamedAnyOld = """
    SELECT EXISTS (SELECT 1 FROM session WHERE end_found_gone < :cut)
      OR EXISTS (SELECT 1 FROM actor WHERE last_seen < :cut)
      OR EXISTS (SELECT 1 FROM flow_run WHERE ended < :cut)
    """

    /// Sessions that ended before the cut and that nothing names. One that another was started inside goes after it.
    static let unnamedSessions = """
    DELETE FROM session WHERE end_found_gone < :cut
      AND id NOT IN (SELECT session FROM flow WHERE session IS NOT NULL)
      AND id NOT IN (SELECT session FROM process WHERE session IS NOT NULL)
      AND id NOT IN (SELECT outer FROM session WHERE outer IS NOT NULL)
      AND id NOT IN (SELECT session FROM flow_minute WHERE session IS NOT NULL)
      AND id NOT IN (SELECT session FROM flow_hour WHERE session IS NOT NULL)
    """

    /// Actors that nothing names, at any age: whatever names one keeps it.
    static let unnamedActors = """
    DELETE FROM actor WHERE NOT EXISTS (SELECT 1 FROM flow WHERE flow.actor = actor.id)
      AND NOT EXISTS (SELECT 1 FROM contact WHERE contact.actor = actor.id)
      AND id NOT IN (SELECT actor FROM session)
      AND id NOT IN (SELECT actor FROM process)
      AND id NOT IN (SELECT actor FROM flow_minute)
      AND id NOT IN (SELECT actor FROM flow_hour)
    """

    /// Runs that ended before the cut and that nothing names.
    static let unnamedRuns = """
    DELETE FROM flow_run WHERE ended < :cut
      AND NOT EXISTS (SELECT 1 FROM flow_coverage WHERE flow_coverage.run = flow_run.id)
      AND id NOT IN (SELECT run FROM flow)
    """

    /// SQLite's own check of every table that refers to a session, an actor or a run: how many of their references name
    /// a row that is not there.
    static let danglingReferences = """
    SELECT (SELECT count(*) FROM pragma_foreign_key_check('session'))
      + (SELECT count(*) FROM pragma_foreign_key_check('process'))
      + (SELECT count(*) FROM pragma_foreign_key_check('contact'))
      + (SELECT count(*) FROM pragma_foreign_key_check('flow'))
      + (SELECT count(*) FROM pragma_foreign_key_check('flow_coverage'))
      + (SELECT count(*) FROM pragma_foreign_key_check('flow_minute'))
      + (SELECT count(*) FROM pragma_foreign_key_check('flow_hour'))
    """

    // MARK: - Erasing

    /// Every row but destination 1 and the progress. A table that is added must be added here: a test reads the
    /// tables from the schema. The pages the rows were on are left as they are, not written over: that would take as
    /// much room again as the history has, and the compaction that follows leaves none of them.
    static let eraseFlows = """
    PRAGMA secure_delete = FAST;
    DELETE FROM flow_minute; DELETE FROM flow_hour; DELETE FROM flow_coverage; DELETE FROM flow_gap;
    DELETE FROM flow; DELETE FROM contact; DELETE FROM destination WHERE id <> 1; DELETE FROM process;
    DELETE FROM session; DELETE FROM actor; DELETE FROM flow_run
    """

    /// Where the jobs begin again, and when that was: the one fact an erase leaves (`FlowStore.lastErased()`). The next
    /// revision goes on from where it was: a reader's cursor, and a call of the roll-ups that is at work, must never
    /// meet one twice.
    static let eraseMarks = """
    UPDATE flow_progress SET rolled_through_rev = next_rev - 1, retained_on = NULL, retention_reference = NULL,
      contacts_since = NULL, erased_at = :time
    """
}
