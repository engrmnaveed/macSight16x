// SPDX-License-Identifier: Apache-2.0

extension StoreSQL {
    // MARK: - Reading connections

    /// One connection with everything a `FlowRecord` holds, and how far its run covers what may not be known of it.
    static let flowRecord = """
    SELECT flow.rev, flow.connection, flow.run, flow_run.source, flow_run.cov_process, flow_run.cov_remote,
      flow_run.cov_host, flow_run.cov_bytes, flow_run.cov_direction, flow.process_unknown, flow.strength,
      flow.chain_complete, flow.root_running, flow.root_running_unknown, flow.join_flags, flow.tool, flow.tool_unknown,
      flow.transport, flow.local_address, flow.local_port, flow.local_unknown, flow.remote_address, flow.remote_port,
      flow.remote_unknown, flow.direction, flow.direction_unknown, flow.host, flow.host_truncated, flow.host_source,
      flow.host_unknown, flow.destination_unknown, flow.bytes_sent, flow.bytes_received, flow.bytes_unknown,
      flow.first_seen, flow.first_seen_is_start, flow.last_seen, flow.end_time, flow.end_exact, flow.end_in_gap,
      flow.new_for_actor, flow.new_for_actor_unknown, flow.new_for_mac, flow.new_for_mac_unknown, flow.sighted,
      destination.key AS destination_key,
      actor.uuid AS actor_uuid, actor.kind AS actor_kind, actor.key_kind AS actor_key_kind, actor.key AS actor_key,
      actor.key_truncated AS actor_key_truncated, actor.name AS actor_name,
      actor.name_truncated AS actor_name_truncated,
      session.uuid AS session_uuid, session.root_pid, session.root_start, session.agent_key, session.rule,
      session.root_path, session.root_path_truncated, session.root_path_unknown, session.root_signing_id,
      session.root_signing_id_truncated, session.root_team_id, session.root_team_id_truncated, session.root_platform,
      session.root_ad_hoc, session.root_validity, session.root_signing_unknown,
      process.pid, process.start, process.path, process.path_truncated, process.path_unknown, process.name,
      process.name_truncated, process.name_unknown, process.signing_id, process.signing_id_truncated, process.team_id,
      process.team_id_truncated, process.platform, process.ad_hoc, process.validity, process.signing_unknown,
      process.parent_pid, process.parent_start, process.parent_unknown, process.account, process.account_unknown
    FROM flow
      JOIN flow_run ON flow_run.id = flow.run
      JOIN actor ON actor.id = flow.actor
      LEFT JOIN session ON session.id = flow.session
      LEFT JOIN process ON process.id = flow.process
      LEFT JOIN destination ON destination.id = flow.destination
    WHERE flow.id = :id
    """

    static let flowsChanged = "SELECT id, rev FROM flow WHERE rev > :after ORDER BY rev LIMIT :limit"

    /// Reads the index of the open connections, which it names. Left to choose, SQLite walks the revisions' index: that
    /// gives the order for nothing but looks at every connection.
    static let flowsOpen = """
    SELECT id, rev FROM flow INDEXED BY flow_open_connection WHERE end_time IS NULL ORDER BY rev
    """

    /// Which connections are open and of which run, and nothing of where they go.
    static let flowsLeftOpen = """
    SELECT connection, run FROM flow INDEXED BY flow_open_connection WHERE end_time IS NULL ORDER BY rev
    """

    static let flowsFirstSeen = """
    SELECT id, rev FROM flow WHERE first_seen >= :from AND first_seen < :to
    ORDER BY first_seen DESC, id DESC LIMIT :limit
    """

    /// The connections of the day that began at `:start`, from one on, in the order they were first seen. No index has
    /// when a connection ended, so for those first seen before the day this goes through every one that is stored. It
    /// comes to them first, and does so once for a day however many parts the day is read in.
    static let flowsOfDay = """
    SELECT id, first_seen FROM flow INDEXED BY flow_first_seen
    WHERE first_seen >= :seconds AND (first_seen > :seconds OR id > :id)
      AND (first_seen >= :start OR end_time IS NULL OR end_time >= :start)
    ORDER BY first_seen, id LIMIT :limit
    """

    static let flowsOfActor = """
    SELECT id, rev FROM flow WHERE actor = (SELECT actor.id FROM actor WHERE actor.uuid = :uuid)
      AND first_seen >= :from AND first_seen < :to
    ORDER BY first_seen DESC, id DESC LIMIT :limit
    """

    static let flowsOfSession = """
    SELECT id, rev FROM flow WHERE session = (SELECT session.id FROM session WHERE session.uuid = :uuid)
      AND first_seen >= :from AND first_seen < :to
    ORDER BY first_seen DESC, id DESC LIMIT :limit
    """

    static let flowsOfDestination = """
    SELECT id, rev FROM flow WHERE destination = (SELECT destination.id FROM destination WHERE destination.key = :key)
      AND first_seen >= :from AND first_seen < :to
    ORDER BY first_seen DESC, id DESC LIMIT :limit
    """

    // MARK: - Reading runs, gaps and coverage

    static let runByID = "SELECT * FROM flow_run WHERE id = :id"

    static let runsUnfinished = "SELECT * FROM flow_run WHERE ended IS NULL ORDER BY id"

    static let runLatest = "SELECT * FROM flow_run WHERE source = :source ORDER BY id DESC LIMIT 1"

    static let runsDuring = """
    SELECT * FROM flow_run WHERE started < :to AND (ended IS NULL OR ended >= :from) ORDER BY id
    """

    static let gapsDuring = """
    SELECT * FROM flow_gap WHERE start < :to AND finish > :from ORDER BY source, stream, start, reason
    """

    static let coverageDuring = """
    SELECT * FROM flow_coverage WHERE run = :run AND minute < :to AND minute + 60 > :from ORDER BY minute
    """

    /// The longest time between two looks in the minutes of a run that end after `:start`.
    static let longestInterval = """
    SELECT max(interval_ms) AS interval_ms FROM flow_coverage WHERE run = :run AND minute > :start - 60
    """

    static let earliestRun = "SELECT min(started) AS started FROM flow_run"

    static let lastErased = "SELECT erased_at FROM flow_progress WHERE id = 1"

    /// The wall clock less store time, as the last pull left them.
    static let clockSkew = "SELECT clock_skew FROM metric_progress WHERE id = 1"

    // MARK: - Reading sessions

    static let sessionByID = """
    SELECT session.*, actor.uuid AS actor_uuid, actor.kind AS actor_kind, actor.key_kind AS actor_key_kind,
      actor.key AS actor_key, actor.key_truncated AS actor_key_truncated, actor.name AS actor_name,
      actor.name_truncated AS actor_name_truncated,
      around.uuid AS outer_uuid, around.root_pid AS outer_pid, around.root_start AS outer_start,
      around.agent_key AS outer_agent_key, around.rule AS outer_rule
    FROM session JOIN actor ON actor.id = session.actor LEFT JOIN session AS around ON around.id = session.outer
    WHERE session.uuid = :uuid
    """

    static let sessionsDuring = """
    SELECT session.*, actor.uuid AS actor_uuid, actor.kind AS actor_kind, actor.key_kind AS actor_key_kind,
      actor.key AS actor_key, actor.key_truncated AS actor_key_truncated, actor.name AS actor_name,
      actor.name_truncated AS actor_name_truncated,
      around.uuid AS outer_uuid, around.root_pid AS outer_pid, around.root_start AS outer_start,
      around.agent_key AS outer_agent_key, around.rule AS outer_rule
    FROM session JOIN actor ON actor.id = session.actor LEFT JOIN session AS around ON around.id = session.outer
    WHERE session.first_seen < :to AND (session.end_found_gone IS NULL OR session.end_found_gone >= :from)
    ORDER BY session.first_seen DESC, session.id DESC LIMIT :limit
    """

    static let sessionsLeftOpen = """
    SELECT session.*, actor.uuid AS actor_uuid, actor.kind AS actor_kind, actor.key_kind AS actor_key_kind,
      actor.key AS actor_key, actor.key_truncated AS actor_key_truncated, actor.name AS actor_name,
      actor.name_truncated AS actor_name_truncated,
      around.uuid AS outer_uuid, around.root_pid AS outer_pid, around.root_start AS outer_start,
      around.agent_key AS outer_agent_key, around.rule AS outer_rule
    FROM session JOIN actor ON actor.id = session.actor LEFT JOIN session AS around ON around.id = session.outer
    WHERE session.end_found_gone IS NULL ORDER BY session.id
    """
}
