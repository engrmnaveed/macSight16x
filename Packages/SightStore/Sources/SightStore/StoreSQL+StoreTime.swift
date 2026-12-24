// SPDX-License-Identifier: Apache-2.0

/// Moving what the flow tables hold to a corrected store time, and asking whether it may move (store.md §7).
///
/// A time moves when it lies between `:from` and `:through`: everything written since a moment does, and nothing else.
/// A row's times keep their order whatever they are, so no CHECK can refuse a move, which would stop the store's clock.
extension StoreSQL {
    // MARK: - Whether store time may be corrected

    /// The last run that is stored.
    static let lastRun = "SELECT max(id) FROM flow_run"

    /// Whether a run from before this start, so up to `:before`, keeps what moves where it is. What moves is found by
    /// its time, so a run that lies only partly in that stretch would be torn. So would one that this start stands in
    /// the middle of (`:began`), since what gives way ends where the start began. And one that lies in it whole may not
    /// move once its time is known, since it or a run after it settled, or once a roll-up counted a connection of it.
    ///
    /// And whether the last run of a provider is still not ended: this start's pipeline has not opened its own yet, so
    /// nobody has said what a crash left there. What it stored after it was read would be taken for this start's. A run
    /// that has no end and that another came after tells of nothing here.
    ///
    /// A connection that was left open is changed again after it was counted, so its revision does not tell. The minute
    /// it was first seen in does: it then counts its actor. Another connection of that actor's may have been what was
    /// counted there, which costs no more than a correction that is not followed.
    ///
    /// A run is kept for a year, so it stands for everything that was seen under it, the minutes and the hours too. Its
    /// end is the last moment that is stored under it, whatever a crash left there (`runAdvance`).
    static let fixedAmongThem = """
    SELECT EXISTS (SELECT 1 FROM flow_run WHERE id <= :before
      AND started <= :through AND ifnull(ended, read_through) > :from
      AND (started < :from OR ifnull(ended, read_through) > :through
        OR (started < :began AND ifnull(ended, read_through) > :began)
        OR id <= (SELECT ifnull(max(id), 0) FROM flow_run WHERE offset_settled = 1)
        OR EXISTS (SELECT 1 FROM flow JOIN flow_minute ON flow_minute.source = flow_run.source
            AND flow_minute.actor = flow.actor AND minute = CAST(flow.first_seen / 60 AS INTEGER) * 60
          WHERE flow.run = flow_run.id AND flow.first_seen BETWEEN flow_run.started AND :through)))
      OR EXISTS (SELECT 1 FROM flow_run AS last_run WHERE id <= :before AND ended IS NULL
        AND NOT EXISTS (SELECT 1 FROM flow_run AS later WHERE later.source = last_run.source
          AND later.id > last_run.id AND later.id <= :before))
    """

    /// Whether a run stands where what moves would land, or up to a time after it, but for the runs that move
    /// themselves; or the landing is so far back that the flows' retention would delete what is recorded there. A run
    /// that ends at the very moment of the landing is in the way: the two could not be told apart by their times.
    static let flowsInTheWay = """
    SELECT EXISTS (SELECT 1 FROM flow_run WHERE ifnull(ended, read_through) >= :landing AND started < :until
        AND NOT (started BETWEEN :from AND :through))
      OR EXISTS (SELECT 1 FROM flow_progress WHERE retention_reference - :kept > :landing)
    """

    /// When the earliest run began, of those from before what moves that stand where it would land, or up to a time
    /// after it, where neither they nor any run after them settled. Whether one was counted is asked of all that moves
    /// (`fixedAmongThem`).
    static let unsettledInTheWay = """
    SELECT min(started) FROM flow_run WHERE id > (SELECT ifnull(max(id), 0) FROM flow_run WHERE offset_settled = 1)
      AND started < :from AND started < :until AND ifnull(ended, read_through) >= :from + :seconds
    """

    /// The last moment that is stored from a store time on, or some time after it, before a start has written anything:
    /// of the last run, as a crash left it. It can be past how far that run was read, which is never past a connection
    /// that was still held. The pipeline holds fewer changes than are looked through here.
    static let storedJustAfter = """
    SELECT max(last_time) FROM (SELECT read_through AS last_time FROM flow_run
      UNION ALL SELECT * FROM (SELECT ifnull(end_time, last_seen) FROM flow ORDER BY rev DESC LIMIT 20000)
      UNION ALL SELECT ifnull(end_found_gone, first_seen) FROM session
      UNION ALL SELECT exit_time FROM process UNION ALL SELECT finish FROM flow_gap)
    WHERE last_time BETWEEN :time AND :time + :within
    """

    // MARK: - Moving

    /// The minutes of coverage of the runs that move, in two steps, since a minute may move to where the next one
    /// stands: first below zero, where no minute is, then back.
    static let moveCoverageAside = """
    UPDATE flow_coverage SET minute = -(minute + :minutes * 60)
    WHERE run IN (SELECT id FROM flow_run WHERE started BETWEEN :from AND :through)
    """

    static let moveCoverageBack = "UPDATE flow_coverage SET minute = -minute WHERE minute < 0"

    /// The gaps that move are taken out and written again, since a gap is found by when it began.
    static let gapsToMove = """
    SELECT source, stream, start, finish, reason FROM flow_gap WHERE finish >= :from AND start <= :through
    """

    static let gapDelete = """
    DELETE FROM flow_gap WHERE source = :source AND stream = :stream AND start = :start AND reason = :reason
    """

    /// The connections, each with a revision of its own, in the order they had, so that a reader's cursor and the
    /// roll-ups meet them again.
    static let moveFlows = """
    UPDATE flow SET first_seen = moved.first_time, last_seen = max(moved.last_time, moved.first_time),
      end_time = max(moved.end_time, moved.last_time, moved.first_time), rev = moved.revision
    FROM (SELECT id, :next + row_number() OVER (ORDER BY rev) - 1 AS revision,
        iif(first_seen BETWEEN :from AND :through, first_seen + :seconds, first_seen) AS first_time,
        iif(last_seen BETWEEN :from AND :through, last_seen + :seconds, last_seen) AS last_time,
        iif(end_time BETWEEN :from AND :through, end_time + :seconds, end_time) AS end_time
      FROM flow WHERE ifnull(end_time, last_seen) >= :from AND first_seen <= :through) AS moved
    WHERE flow.id = moved.id
    """

    static let moveContacts = """
    UPDATE contact SET
      first_seen = iif(first_seen BETWEEN :from AND :through, first_seen + :seconds, first_seen),
      last_seen = max(iif(last_seen BETWEEN :from AND :through, last_seen + :seconds, last_seen),
        iif(first_seen BETWEEN :from AND :through, first_seen + :seconds, first_seen))
    WHERE last_seen >= :from AND first_seen <= :through
    """

    /// Never destination 1, whose times are 0.
    static let moveDestinations = """
    UPDATE destination SET
      first_seen = iif(first_seen BETWEEN :from AND :through, first_seen + :seconds, first_seen),
      last_seen = max(iif(last_seen BETWEEN :from AND :through, last_seen + :seconds, last_seen),
        iif(first_seen BETWEEN :from AND :through, first_seen + :seconds, first_seen))
    WHERE last_seen >= :from AND first_seen <= :through AND id <> 1
    """

    static let moveActors = """
    UPDATE actor SET
      first_seen = iif(first_seen BETWEEN :from AND :through, first_seen + :seconds, first_seen),
      last_seen = max(iif(last_seen BETWEEN :from AND :through, last_seen + :seconds, last_seen),
        iif(first_seen BETWEEN :from AND :through, first_seen + :seconds, first_seen))
    WHERE last_seen >= :from AND first_seen <= :through
    """

    /// When a process started is the system's to say, and does not move.
    static let moveProcesses = """
    UPDATE process SET
      first_seen = iif(first_seen BETWEEN :from AND :through, first_seen + :seconds, first_seen),
      exit_time = max(iif(exit_time BETWEEN :from AND :through, exit_time + :seconds, exit_time),
        iif(first_seen BETWEEN :from AND :through, first_seen + :seconds, first_seen))
    WHERE ifnull(exit_time, first_seen) >= :from AND first_seen <= :through
    """

    static let moveSessions = """
    UPDATE session SET first_seen = moved.first_time, end_last_seen = max(moved.last_time, moved.first_time),
      end_found_gone = max(moved.gone_time, moved.last_time, moved.first_time)
    FROM (SELECT id,
        iif(first_seen BETWEEN :from AND :through, first_seen + :seconds, first_seen) AS first_time,
        iif(end_last_seen BETWEEN :from AND :through, end_last_seen + :seconds, end_last_seen) AS last_time,
        iif(end_found_gone BETWEEN :from AND :through, end_found_gone + :seconds, end_found_gone) AS gone_time
      FROM session WHERE ifnull(end_found_gone, first_seen) >= :from AND first_seen <= :through) AS moved
    WHERE session.id = moved.id
    """

    static let moveMarks = """
    UPDATE flow_progress SET
      contacts_since = iif(contacts_since BETWEEN :from AND :through, contacts_since + :seconds, contacts_since),
      erased_at = iif(erased_at BETWEEN :from AND :through, erased_at + :seconds, erased_at)
    """

    /// The runs, last: the coverage is found by them. All of a run's times move, and what it adds to its provider's.
    static let moveRuns = """
    UPDATE flow_run SET started = started + :seconds, read_through = read_through + :seconds,
      latest_look = latest_look + :seconds, ended = ended + :seconds, stream_offset = stream_offset + :seconds
    WHERE started BETWEEN :from AND :through
    """

    // MARK: - First sightings, once what moved has passed an earlier run

    /// Whether a run from before this start, so up to `:before`, began in the stretch that what moved went through or
    /// came to stand in.
    static let runPassed = """
    SELECT EXISTS (SELECT 1 FROM flow_run WHERE id <= :before AND started >= :low AND started < :high)
    """

    /// Of what the connections that moved name, now between `:from` and `:through`: when it was first seen, as the
    /// connections still stored tell it, where that is earlier than what is said.
    static let contactsFirst = """
    UPDATE contact SET first_seen = min(first_seen, (SELECT min(flow.first_seen) FROM flow
      WHERE +flow.actor = contact.actor AND flow.destination = contact.destination))
    WHERE (actor, destination) IN (SELECT actor, destination FROM flow WHERE first_seen BETWEEN :from AND :through)
    """

    /// A contact outlives the connections it was made from, so these two go by the contacts too, after them.
    static let destinationsFirst = """
    UPDATE destination SET first_seen = min(first_seen,
      ifnull((SELECT min(contact.first_seen) FROM contact WHERE contact.destination = destination.id), first_seen))
    WHERE id IN (SELECT destination FROM flow WHERE first_seen BETWEEN :from AND :through)
    """

    /// An agent is heard of from the session feed too, whether it connects or not. So this goes by the sessions as
    /// well, after them, and is for every actor whose first sighting is one of what moved.
    static let actorsFirst = """
    UPDATE actor SET first_seen = min(first_seen,
      ifnull((SELECT min(flow.first_seen) FROM flow WHERE flow.actor = actor.id), first_seen),
      ifnull((SELECT min(contact.first_seen) FROM contact WHERE contact.actor = actor.id), first_seen),
      ifnull((SELECT min(session.first_seen) FROM session WHERE session.actor = actor.id), first_seen))
    WHERE id IN (SELECT actor FROM flow WHERE first_seen BETWEEN :from AND :through)
      OR first_seen BETWEEN :from AND :through
    """

    static let processesFirst = """
    UPDATE process SET first_seen = min(first_seen, (SELECT min(flow.first_seen) FROM flow
      WHERE flow.process = process.id))
    WHERE id IN (SELECT process FROM flow WHERE first_seen BETWEEN :from AND :through)
    """

    /// Those too that were only heard of from the session feed. A session seen before what was called its start did not
    /// start then.
    static let sessionsFirst = """
    UPDATE session SET first_seen = earliest.time, first_seen_is_start = 0
    FROM (SELECT session AS id, min(first_seen) AS time FROM flow WHERE session IN
        (SELECT session FROM flow WHERE first_seen BETWEEN :from AND :through
          UNION SELECT id FROM session WHERE first_seen BETWEEN :from AND :through) GROUP BY session) AS earliest
    WHERE session.id = earliest.id AND earliest.time < session.first_seen
    """

    static let contactsSinceFirstRun = """
    UPDATE flow_progress SET contacts_since = min(contacts_since, (SELECT min(started) FROM flow_run))
    """

    // MARK: - Settling

    /// The time of these runs is corrected no more.
    static let settleRuns = """
    UPDATE flow_run SET offset_settled = 1 WHERE offset_settled = 0 AND started BETWEEN :from AND :through
    """
}
