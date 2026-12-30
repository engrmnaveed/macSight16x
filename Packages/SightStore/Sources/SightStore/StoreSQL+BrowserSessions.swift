// SPDX-License-Identifier: Apache-2.0

/// Finding the agents' sessions that a list says are a browser's, or may be one's, and clearing where they connected
/// (store.md §15.8).
///
/// A list is bound as one value, a JSON array that the statement takes apart. Nothing holds the minutes and the hours
/// by session, so whatever asks for a session's goes through the whole of both tables, once.
extension StoreSQL {
    // MARK: - Finding the sessions

    /// The program of every session there is, each once, with the agent it was recognized as.
    static let sessionPrograms = """
    SELECT DISTINCT agent_key, root_path, root_path_truncated, root_path_unknown, root_signing_id,
      root_signing_id_truncated, root_team_id, root_team_id_truncated, root_platform, root_ad_hoc, root_validity,
      root_signing_unknown, root_signing_none
    FROM session
    """

    /// The sessions of some agents, each with its program.
    static let sessionsOfAgents = """
    SELECT id, actor, first_seen, agent_key, root_path, root_path_truncated, root_path_unknown, root_signing_id,
      root_signing_id_truncated, root_team_id, root_team_id_truncated, root_platform, root_ad_hoc, root_validity,
      root_signing_unknown, root_signing_none
    FROM session WHERE agent_key IN (SELECT value FROM json_each(:agents)) ORDER BY id
    """

    /// Whether anything stored of some sessions says where one of them connected.
    static let sessionsLeft = """
    SELECT EXISTS (SELECT 1 FROM flow INDEXED BY flow_session_first_seen
        WHERE session IN (SELECT value FROM json_each(:sessions)) AND destination IS NOT 1)
      OR EXISTS (SELECT 1 FROM flow_minute
        WHERE session IN (SELECT value FROM json_each(:sessions)) AND destination IS NOT 1)
      OR EXISTS (SELECT 1 FROM flow_hour
        WHERE session IN (SELECT value FROM json_each(:sessions)) AND class <> 3)
    """

    // MARK: - What the clearing meets

    /// Every connection to clear, as `programFound` gives a program's.
    static let sessionFound = """
    SELECT id, actor, session, destination, first_seen, new_for_mac,
      (join_flags & 16) = 16 AND rev > (SELECT ifnull(rolled_through_rev, 0) FROM flow_progress) AS unrolled
    FROM flow INDEXED BY flow_session_first_seen
    WHERE session IN (SELECT value FROM json_each(:sessions)) AND destination IS NOT 1
    """

    /// The rows of some sessions' minutes that say where. A far end that was not known is at no place.
    static let sessionMinutesFound = """
    SELECT session, minute, destination FROM flow_minute
    WHERE session IN (SELECT value FROM json_each(:sessions)) AND destination IS NOT 1
    """

    /// Every row of some sessions' hours, and whether it says where.
    static let sessionHoursFound = """
    SELECT session, hour, class <> 3 AS says_where FROM flow_hour
    WHERE session IN (SELECT value FROM json_each(:sessions))
    """

    // MARK: - Clearing

    /// When the first of a session's connections was first seen after as many of them from a time on.
    static let sessionBound = """
    SELECT first_seen FROM flow INDEXED BY flow_session_first_seen WHERE session = :session AND first_seen >= :from
    ORDER BY first_seen LIMIT 1 OFFSET :count
    """

    /// What the scrub does to a listed actor's rows (`scrubFlows`), done to a session's of a span.
    static let sessionFlows = """
    UPDATE flow SET
      local_address = NULL, local_port = NULL, local_unknown = 3,
      remote_address = NULL, remote_port = NULL, remote_unknown = 3,
      host = NULL, host_truncated = 0, host_source = NULL, host_unknown = 3,
      new_for_actor = NULL, new_for_actor_unknown = 3, new_for_mac = NULL, new_for_mac_unknown = 3,
      destination = 1, destination_unknown = NULL, rev = numbered.revision
    FROM (SELECT id, :next + row_number() OVER (ORDER BY rev) - 1 AS revision
      FROM flow INDEXED BY flow_session_first_seen
      WHERE session = :session AND first_seen >= :from AND first_seen < :to AND destination IS NOT 1) AS numbered
    WHERE flow.id = numbered.id
    """

    /// Some sessions' rows of some minutes added up as `scrubMinuteTotals` does it.
    static let sessionMinuteTotals = """
    SELECT minute AS start, source, actor, session, sum(connections) AS connections,
      sum(exact_starts) AS exact_starts, sum(ended) AS ended, sum(bytes_known) AS bytes_known,
      sum(bytes_unknown) AS bytes_unknown, sum(bytes_sent >> 32) AS sent_high,
      sum(bytes_sent & 4294967295) AS sent_low, sum(bytes_received >> 32) AS received_high,
      sum(bytes_received & 4294967295) AS received_low
    FROM flow_minute WHERE minute IN (SELECT value FROM json_each(:starts))
      AND session IN (SELECT value FROM json_each(:sessions))
    GROUP BY minute, source, actor, session HAVING max(destination IS NOT 1) = 1
    """

    /// The same for their rows of some hours.
    static let sessionHourTotals = """
    SELECT hour AS start, source, actor, session, sum(connections) AS connections,
      sum(exact_starts) AS exact_starts, sum(ended) AS ended, sum(bytes_known) AS bytes_known,
      sum(bytes_unknown) AS bytes_unknown, sum(bytes_sent >> 32) AS sent_high,
      sum(bytes_sent & 4294967295) AS sent_low, sum(bytes_received >> 32) AS received_high,
      sum(bytes_received & 4294967295) AS received_low
    FROM flow_hour WHERE hour IN (SELECT value FROM json_each(:starts))
      AND session IN (SELECT value FROM json_each(:sessions))
    GROUP BY hour, source, actor, session HAVING max(class <> 3) = 1
    """
}
