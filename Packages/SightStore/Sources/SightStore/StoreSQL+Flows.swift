// SPDX-License-Identifier: Apache-2.0

extension StoreSQL {
    // MARK: - Writing connections

    static let flowInsert = """
    INSERT INTO flow (connection, run, process, process_unknown, actor, session, strength, chain_complete,
      root_running, root_running_unknown, join_flags, tool, tool_unknown, transport,
      local_address, local_port, local_unknown, remote_address, remote_port, remote_unknown,
      direction, direction_unknown, host, host_truncated, host_source, host_unknown,
      destination, destination_unknown, bytes_sent, bytes_received, bytes_unknown,
      first_seen, first_seen_is_start, last_seen, end_time, end_exact, end_in_gap,
      new_for_actor, new_for_actor_unknown, new_for_mac, new_for_mac_unknown, sighted, rev)
    VALUES (:connection, :run, :process, :process_unknown, :actor, :session, :strength, :chain_complete,
      :root_running, :root_running_unknown, :join_flags, :tool, :tool_unknown, :transport,
      :local_address, :local_port, :local_unknown, :remote_address, :remote_port, :remote_unknown,
      :direction, :direction_unknown, :host, :host_truncated, :host_source, :host_unknown,
      :destination, :destination_unknown, :bytes_sent, :bytes_received, :bytes_unknown,
      :first_seen, :first_seen_is_start, :last_seen, :end_time, :end_exact, :end_in_gap,
      :new_for_actor, :new_for_actor_unknown, :new_for_mac, :new_for_mac_unknown, :sighted, :rev)
    """

    /// What a later change needs to know of the open row it changes.
    static let flowOpenRow = """
    SELECT id, run, actor, process, destination, first_seen, last_seen, join_flags, new_for_actor, new_for_mac
    FROM flow WHERE connection = :connection AND end_time IS NULL
    """

    /// The same of a connection that has ended and still has its provisional answer, the latest if there are several.
    /// Only open rows are indexed by connection, so it is looked for among those of its process.
    static let flowEndedRow = """
    SELECT id, run, actor, process, destination, first_seen, last_seen, join_flags, new_for_actor, new_for_mac
    FROM flow WHERE process = :process AND connection = :connection AND end_time IS NOT NULL AND (join_flags & 1) = 1
    ORDER BY id DESC LIMIT 1
    """

    /// A later record's facts. The two ends and the host are only compared: a record that would change them changes no
    /// row, and the store refuses it. A row whose far end is not kept (destination 1) takes the rest of any record: the
    /// store may have cleared it without telling whoever writes. An end held at a later last sighting than its own is
    /// no longer exact.
    static let flowUpdate = """
    UPDATE flow SET
      bytes_sent = :bytes_sent, bytes_received = :bytes_received, bytes_unknown = :bytes_unknown,
      last_seen = max(last_seen, :last_seen),
      end_time = max(:end_time, last_seen),
      end_exact = CASE WHEN :end_time < last_seen THEN 0 ELSE :end_exact END,
      end_in_gap = :end_in_gap, sighted = :sighted, rev = :rev
    WHERE id = :id AND end_time IS NULL AND (destination IS 1
      OR (local_address IS :local_address AND local_port IS :local_port AND local_unknown IS :local_unknown
        AND remote_address IS :remote_address AND remote_port IS :remote_port AND remote_unknown IS :remote_unknown
        AND host IS :host AND host_truncated = :host_truncated AND host_source IS :host_source
        AND host_unknown IS :host_unknown))
    """

    /// An end inside a gap: not exact, with no counts. The last sighting moves to the given look only on a row the
    /// looks still saw, and the end is never before it.
    static let flowEndInsideGap = """
    UPDATE flow SET
      last_seen = CASE WHEN sighted = 1 THEN max(last_seen, ifnull(:last_seen, last_seen)) ELSE last_seen END,
      end_time = max(:end_time,
        CASE WHEN sighted = 1 THEN max(last_seen, ifnull(:last_seen, last_seen)) ELSE last_seen END),
      end_exact = 0, end_in_gap = 1,
      bytes_sent = NULL, bytes_received = NULL, bytes_unknown = :bytes_unknown, rev = :rev
    WHERE id = :id AND end_time IS NULL
    """

    /// The one revision of a provisional answer (join flag 1).
    static let flowRevise = """
    UPDATE flow SET actor = :actor, session = :session, strength = :strength, chain_complete = :chain_complete,
      root_running = :root_running, root_running_unknown = :root_running_unknown, join_flags = :join_flags,
      tool = :tool, tool_unknown = :tool_unknown, rev = :rev
    WHERE id = :id AND (join_flags & 1) = 1
    """

    /// Clears the far end of one connection that a revision gave to a browser: the columns the scrub clears.
    static let flowForgetFarEnd = """
    UPDATE flow SET
      local_address = NULL, local_port = NULL, local_unknown = 3,
      remote_address = NULL, remote_port = NULL, remote_unknown = 3,
      host = NULL, host_truncated = 0, host_source = NULL, host_unknown = 3,
      new_for_actor = NULL, new_for_actor_unknown = 3, new_for_mac = NULL, new_for_mac_unknown = 3,
      destination = 1, destination_unknown = NULL
    WHERE id = :id
    """

    static let flowLastSeen = "SELECT last_seen FROM flow WHERE id = :id"

    // MARK: - The browser scrub

    /// Every app and program, by the unique index on their keys. Which of them a list holds is not for SQL to say.
    static let scrubActors = """
    SELECT id, key_kind AS actor_key_kind, key AS actor_key, key_truncated AS actor_key_truncated
    FROM actor WHERE key_kind IN (1, 2) ORDER BY id
    """

    /// Every destination an actor's stored rows name, but the one that stands for what is not kept. With each, whether
    /// something else reached it before the actor did: the first connection the actor made there is still stored, and
    /// says that it was not new for this Mac.
    static let scrubCandidates = """
    SELECT place.destination AS destination, EXISTS (SELECT 1 FROM flow AS earliest
      WHERE earliest.id = (SELECT min(own.id) FROM flow AS own
          WHERE +own.actor = :actor AND own.destination = place.destination)
        AND earliest.new_for_mac = 0
        AND NOT EXISTS (SELECT 1 FROM contact WHERE contact.actor = :actor
          AND contact.destination = place.destination AND contact.first_seen < earliest.first_seen
          AND NOT EXISTS (SELECT 1 FROM flow AS stored WHERE stored.destination = contact.destination
            AND stored.first_seen = contact.first_seen AND +stored.actor = contact.actor))) AS others_before
    FROM (SELECT destination FROM contact WHERE actor = :actor
      UNION SELECT destination FROM flow WHERE actor = :actor AND destination > 1
      UNION SELECT destination FROM flow_minute WHERE actor = :actor AND destination > 1) AS place
    """

    /// When each connection the scrub is about to clear was first seen, of those that were revised (join flag 16) and
    /// changed since the roll-ups were last made.
    static let scrubUnrolled = """
    SELECT DISTINCT first_seen FROM flow WHERE actor = :actor AND remote_unknown IS NOT 3
      AND (join_flags & 16) = 16 AND rev > (SELECT ifnull(rolled_through_rev, 0) FROM flow_progress)
    """

    /// The scrub itself (store.md §15.8): neither end, no host, no first contact, and the destination not kept, each
    /// row with a revision of its own so that a reader's cursor meets it again.
    static let scrubFlows = """
    UPDATE flow SET
      local_address = NULL, local_port = NULL, local_unknown = 3,
      remote_address = NULL, remote_port = NULL, remote_unknown = 3,
      host = NULL, host_truncated = 0, host_source = NULL, host_unknown = 3,
      new_for_actor = NULL, new_for_actor_unknown = 3, new_for_mac = NULL, new_for_mac_unknown = 3,
      destination = 1, destination_unknown = NULL, rev = numbered.revision
    FROM (SELECT id, :next + row_number() OVER (ORDER BY rev) - 1 AS revision FROM flow
      WHERE actor = :actor AND remote_unknown IS NOT 3) AS numbered
    WHERE flow.id = numbered.id
    """

    static let scrubContacts = "DELETE FROM contact WHERE actor = :actor"

    /// An actor's minutes that name a destination, each with every row of the same minute, source and session folded
    /// into one. The byte sums come in two halves, so that no sum of theirs can overflow.
    static let scrubMinuteTotals = """
    SELECT minute AS start, source, session, sum(connections) AS connections, sum(exact_starts) AS exact_starts,
      sum(ended) AS ended, sum(bytes_known) AS bytes_known, sum(bytes_unknown) AS bytes_unknown,
      sum(bytes_sent >> 32) AS sent_high, sum(bytes_sent & 4294967295) AS sent_low,
      sum(bytes_received >> 32) AS received_high, sum(bytes_received & 4294967295) AS received_low
    FROM flow_minute WHERE actor = :actor
    GROUP BY minute, source, session HAVING max(destination IS NOT 1) = 1
    """

    static let scrubMinuteDelete = """
    DELETE FROM flow_minute WHERE minute = :start AND source = :source AND actor = :actor
      AND ifnull(session, -1) = ifnull(:session, -1)
    """

    /// The same for an actor's hours.
    static let scrubHourTotals = """
    SELECT hour AS start, source, session, sum(connections) AS connections, sum(exact_starts) AS exact_starts,
      sum(ended) AS ended, sum(bytes_known) AS bytes_known, sum(bytes_unknown) AS bytes_unknown,
      sum(bytes_sent >> 32) AS sent_high, sum(bytes_sent & 4294967295) AS sent_low,
      sum(bytes_received >> 32) AS received_high, sum(bytes_received & 4294967295) AS received_low
    FROM flow_hour WHERE actor = :actor
    GROUP BY hour, source, session HAVING max(class <> 3) = 1
    """

    static let scrubHourDelete = """
    DELETE FROM flow_hour WHERE hour = :start AND source = :source AND actor = :actor
      AND ifnull(session, -1) = ifnull(:session, -1)
    """
}
