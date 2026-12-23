// SPDX-License-Identifier: Apache-2.0

extension StoreSQL {
    // MARK: - What changed

    /// How far the roll-ups have reached, and the time ages are measured from.
    static let rollUpMarks = """
    SELECT ifnull(rolled_through_rev, 0) AS through, next_rev, retention_reference FROM flow_progress
    """

    static let rollUpSave = "UPDATE flow_progress SET rolled_through_rev = :through"

    static let rollUpChanged = "SELECT rev, first_seen FROM flow WHERE rev > :after ORDER BY rev LIMIT :limit"

    /// When each connection of a span that changed since was first seen. It names the revisions' index: left to choose,
    /// SQLite may walk the whole span.
    static let rollUpChangedIn = """
    SELECT DISTINCT first_seen FROM flow INDEXED BY flow_rev
    WHERE rev > :after AND first_seen >= :from AND first_seen < :to
    """

    // MARK: - Making them

    /// The connections first seen in a span, by who made them and where they went. The byte sums come in two halves, so
    /// that no sum of theirs can overflow.
    static let rollUpTotals = """
    SELECT flow_run.source AS source, flow.actor AS actor, flow.session AS session, flow.destination AS destination,
      count(*) AS connections, sum(flow.first_seen_is_start) AS exact_starts,
      sum(flow.end_time IS NOT NULL) AS ended, count(flow.bytes_sent) AS bytes_known,
      count(*) - count(flow.bytes_sent) AS bytes_unknown,
      sum(flow.bytes_sent >> 32) AS sent_high, sum(flow.bytes_sent & 4294967295) AS sent_low,
      sum(flow.bytes_received >> 32) AS received_high, sum(flow.bytes_received & 4294967295) AS received_low
    FROM flow JOIN flow_run ON flow_run.id = flow.run
    WHERE flow.first_seen >= :from AND flow.first_seen < :to
    GROUP BY flow_run.source, flow.actor, flow.session, flow.destination
    """

    static let destinationKey = "SELECT key FROM destination WHERE id = :id"

    // MARK: - The stored rows

    static let minutesStored = """
    SELECT minute AS start, source, actor, session, destination, connections, exact_starts, ended, bytes_known,
      bytes_unknown, bytes_sent >> 32 AS sent_high, bytes_sent & 4294967295 AS sent_low,
      bytes_received >> 32 AS received_high, bytes_received & 4294967295 AS received_low
    FROM flow_minute WHERE minute >= :from AND minute < :to
    """

    static let minuteStore = """
    INSERT INTO flow_minute (minute, source, actor, session, destination, connections, exact_starts, ended,
      bytes_sent, bytes_received, bytes_known, bytes_unknown)
    VALUES (:start, :source, :actor, :session, :destination, :connections, :exact_starts, :ended,
      :bytes_sent, :bytes_received, :bytes_known, :bytes_unknown)
    ON CONFLICT (minute, source, actor, ifnull(session, -1), ifnull(destination, -1)) DO UPDATE SET
      connections = excluded.connections, exact_starts = excluded.exact_starts, ended = excluded.ended,
      bytes_sent = excluded.bytes_sent, bytes_received = excluded.bytes_received,
      bytes_known = excluded.bytes_known, bytes_unknown = excluded.bytes_unknown
    """

    static let minuteDelete = """
    DELETE FROM flow_minute WHERE minute = :start AND source = :source AND actor = :actor
      AND ifnull(session, -1) = ifnull(:session, -1) AND ifnull(destination, -1) = ifnull(:destination, -1)
    """

    static let hoursStored = """
    SELECT hour AS start, source, actor, session, class, service_key, connections, exact_starts, ended, bytes_known,
      bytes_unknown, bytes_sent >> 32 AS sent_high, bytes_sent & 4294967295 AS sent_low,
      bytes_received >> 32 AS received_high, bytes_received & 4294967295 AS received_low
    FROM flow_hour WHERE hour >= :from AND hour < :to
    """

    static let hourStore = """
    INSERT INTO flow_hour (hour, source, actor, session, class, service_key, connections, exact_starts, ended,
      bytes_sent, bytes_received, bytes_known, bytes_unknown)
    VALUES (:start, :source, :actor, :session, :class, :service_key, :connections, :exact_starts, :ended,
      :bytes_sent, :bytes_received, :bytes_known, :bytes_unknown)
    ON CONFLICT (hour, source, actor, ifnull(session, -1), class, ifnull(service_key, '')) DO UPDATE SET
      connections = excluded.connections, exact_starts = excluded.exact_starts, ended = excluded.ended,
      bytes_sent = excluded.bytes_sent, bytes_received = excluded.bytes_received,
      bytes_known = excluded.bytes_known, bytes_unknown = excluded.bytes_unknown
    """

    static let hourDelete = """
    DELETE FROM flow_hour WHERE hour = :start AND source = :source AND actor = :actor
      AND ifnull(session, -1) = ifnull(:session, -1) AND class = :class
      AND ifnull(service_key, '') = ifnull(:service_key, '')
    """

    // MARK: - Reading them

    /// Each hour of a span that counted more connections than are still stored, and how many more.
    static let hoursShort = """
    SELECT hour, counted - stored AS missing FROM (SELECT hour, sum(connections) AS counted,
        (SELECT count(*) FROM flow WHERE first_seen >= hour AND first_seen < hour + 3600) AS stored
      FROM flow_hour WHERE hour >= :from AND hour < :to GROUP BY hour)
    WHERE counted > stored ORDER BY hour
    """

    static let rollUpActor = """
    SELECT uuid AS actor_uuid, kind AS actor_kind, key_kind AS actor_key_kind, key AS actor_key,
      key_truncated AS actor_key_truncated, name AS actor_name, name_truncated AS actor_name_truncated
    FROM actor WHERE id = :id
    """

    static let rollUpSession = "SELECT uuid FROM session WHERE id = :id"
}
