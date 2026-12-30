// SPDX-License-Identifier: Apache-2.0

extension StoreSQL {
    // MARK: - Runs and progress

    static let runInsert = """
    INSERT INTO flow_run (source, started, read_through, stream_offset, offset_settled, scope, cov_existence,
      cov_process, cov_remote, cov_host, cov_bytes, cov_start_end, cov_direction, name_sources, can_enforce)
    VALUES (:source, :started, :started, :stream_offset, :offset_settled, :scope, :cov_existence,
      :cov_process, :cov_remote, :cov_host, :cov_bytes, :cov_start_end, :cov_direction, :name_sources, :can_enforce)
    """

    /// Contact history begins at the earliest run opened since the store was made or erased.
    static let contactsSinceLower = """
    UPDATE flow_progress SET contacts_since = min(ifnull(contacts_since, :started), :started) WHERE id = 1
    """

    /// Moves a run on. Nothing goes back, a run that ended stays ended, and its end is never before what was read, nor
    /// before the last moment that is stored under it. After a crash that can be the later one: a run is not read past
    /// a connection that is still held. An end inside a gap is the next start's to set, and is none of the run's. The
    /// pipeline holds fewer changes than are looked through here.
    static let runAdvance = """
    UPDATE flow_run SET
      read_through = max(read_through, :read_through),
      latest_look = CASE WHEN latest_look IS NULL OR :latest_look > latest_look
        THEN :latest_look ELSE latest_look END,
      ended = CASE WHEN ended IS NULL AND :ended IS NULL THEN NULL
        ELSE max(ifnull(ended, :ended), ifnull(:ended, ended), read_through, :read_through, ifnull(
          (SELECT max(iif(end_in_gap, last_seen, ifnull(end_time, last_seen)))
            FROM (SELECT run, last_seen, end_time, end_in_gap FROM flow ORDER BY rev DESC LIMIT 20000)
            WHERE run = :run), started)) END
    WHERE id = :run
    """

    static let nextRevision = "SELECT next_rev FROM flow_progress WHERE id = 1"

    static let nextRevisionRaise = "UPDATE flow_progress SET next_rev = max(next_rev, :next) WHERE id = 1"

    /// How many whole minutes, up to a limit, the store has contact history for: distinct minutes since the history
    /// began in which a provider was looking (state 0) with no gap on its connection stream (stream 0), and in which
    /// its looks left no program unread (reason 7, on its process stream).
    ///
    /// A gap whose stream, provider or reason is a code this version does not know may be one of these too, as
    /// `FlowRow.flowGaps()` reads it, and no minute of a run whose provider is one counts. Demo mode's (2) is never
    /// written, so it is one. Such gaps are looked for once and apart, so that the others are still found by their key.
    static let contactHistoryMinutes = """
    WITH unclear AS MATERIALIZED (
      SELECT source, start, finish FROM flow_gap
      WHERE stream NOT IN (0, 1) OR (stream = 1 AND reason NOT BETWEEN 0 AND 7)
        OR (source NOT IN (0, 1) AND (stream = 0 OR reason = 7)))
    SELECT count(*) FROM (
      SELECT DISTINCT flow_coverage.minute FROM flow_coverage JOIN flow_run ON flow_run.id = flow_coverage.run
      WHERE flow_coverage.state = 0 AND flow_run.source IN (0, 1)
        AND flow_coverage.minute >= (SELECT contacts_since FROM flow_progress WHERE id = 1)
        AND NOT EXISTS (SELECT 1 FROM flow_gap WHERE flow_gap.source = flow_run.source AND flow_gap.stream IN (0, 1)
          AND flow_gap.start < flow_coverage.minute + 60 AND flow_gap.finish > flow_coverage.minute
          AND (flow_gap.stream = 0 OR flow_gap.reason = 7))
        AND NOT EXISTS (SELECT 1 FROM unclear
          WHERE (unclear.source = flow_run.source OR unclear.source NOT IN (0, 1))
          AND unclear.start < flow_coverage.minute + 60 AND unclear.finish > flow_coverage.minute)
      LIMIT :limit)
    """

    // MARK: - Actors

    static let actorFind = """
    SELECT id FROM actor WHERE key_kind = :key_kind AND key = :key AND key_truncated = :key_truncated
    """

    static let actorInsert = """
    INSERT INTO actor (uuid, kind, key_kind, key, key_truncated, name, name_truncated, first_seen, last_seen)
    VALUES (:uuid, :kind, :key_kind, :key, :key_truncated, :name, :name_truncated, :first_seen, :last_seen)
    """

    static let actorSeen = """
    UPDATE actor SET first_seen = min(first_seen, :first_seen), last_seen = max(last_seen, :last_seen)
    WHERE id = :id AND (first_seen > :first_seen OR last_seen < :last_seen)
    """

    /// A registry agent's name and kind, as the registry gives them now.
    static let actorRename = """
    UPDATE actor SET name = :name, name_truncated = :name_truncated, kind = :kind
    WHERE id = :id AND key_kind = 0
      AND (name IS NOT :name OR name_truncated <> :name_truncated OR kind <> :kind)
    """

    /// A session's kind is its actor's: 1 for a bot (actor kind 2), else 0.
    static let sessionsFollowActor = """
    UPDATE session SET kind = (SELECT actor.kind = 2 FROM actor WHERE actor.id = :actor) WHERE actor = :actor
    """

    // MARK: - Sessions

    static let sessionFind = """
    SELECT id FROM session
    WHERE root_pid = :root_pid AND root_start = :root_start AND agent_key = :agent_key AND rule = :rule
    """

    static let sessionInsert = """
    INSERT INTO session (uuid, actor, root_pid, root_start, agent_key, rule, kind, outer, chain_complete,
      project_uuid, project_path, project_path_truncated, project_none, project_unknown,
      host_name, host_none, host_unknown, first_seen, first_seen_is_start, end_last_seen, end_found_gone, end_exact,
      root_path, root_path_truncated, root_path_unknown, root_signing_id, root_signing_id_truncated, root_team_id,
      root_team_id_truncated, root_platform, root_ad_hoc, root_validity, root_signing_unknown, root_signing_none)
    VALUES (:uuid, :actor, :root_pid, :root_start, :agent_key, :rule,
      (SELECT actor.kind = 2 FROM actor WHERE actor.id = :actor), :outer, :chain_complete,
      :project_uuid, :project_path, :project_path_truncated, :project_none, :project_unknown,
      :host_name, :host_none, :host_unknown, :first_seen, :first_seen_is_start,
      max(:end_last_seen, :first_seen), max(:end_found_gone, :first_seen), :end_exact,
      :root_path, :root_path_truncated, :root_path_unknown, :root_signing_id, :root_signing_id_truncated,
      :root_team_id, :root_team_id_truncated, :root_platform, :root_ad_hoc, :root_validity, :root_signing_unknown,
      :root_signing_none)
    """

    /// What a session's latest facts change. Its first sighting only moves earlier, the outer session it was first
    /// given stays, and its end, whose latest answer stands, is held at its first sighting or after.
    static let sessionUpdate = """
    UPDATE session SET
      outer = ifnull(outer, :outer),
      chain_complete = :chain_complete,
      first_seen = min(first_seen, :first_seen),
      first_seen_is_start = CASE WHEN :first_seen < first_seen THEN :first_seen_is_start
        WHEN :first_seen = first_seen THEN max(first_seen_is_start, :first_seen_is_start)
        ELSE first_seen_is_start END,
      end_last_seen = max(:end_last_seen, min(first_seen, :first_seen)),
      end_found_gone = max(:end_found_gone, min(first_seen, :first_seen)),
      end_exact = :end_exact
    WHERE id = :id
    """

    /// Writes a session's project where none was known because no provider gave it. One the store cleared (reason 3)
    /// stays cleared, and a known answer stays.
    static let sessionProjectLearn = """
    UPDATE session SET project_uuid = :project_uuid, project_path = :project_path,
      project_path_truncated = :project_path_truncated, project_none = :project_none, project_unknown = NULL
    WHERE id = :id AND project_unknown IN (1, 2)
    """

    /// Adds the identifier of a project first written with only its path.
    static let sessionProjectName = """
    UPDATE session SET project_uuid = :project_uuid
    WHERE id = :id AND project_uuid IS NULL AND project_path = :project_path
      AND project_path_truncated = :project_path_truncated
    """

    /// The same as `sessionProjectLearn`, for the app or program a session was started from.
    static let sessionHostLearn = """
    UPDATE session SET host_name = :host_name, host_none = :host_none, host_unknown = NULL
    WHERE id = :id AND host_unknown IN (1, 2)
    """

    // MARK: - Processes

    static let processFind = "SELECT id FROM process WHERE pid = :pid AND start = :start"

    /// The program on a process's row: what says whether where the process connects may be stored.
    static let processProgram = """
    SELECT path, path_truncated, signing_id, signing_id_truncated, team_id, team_id_truncated, platform, ad_hoc,
      validity, signing_none
    FROM process WHERE id = :id
    """

    static let processInsert = """
    INSERT INTO process (pid, start, path, path_truncated, path_unknown, name, name_truncated, name_unknown,
      signing_id, signing_id_truncated, team_id, team_id_truncated, platform, ad_hoc, validity, signing_unknown,
      signing_none, parent_pid, parent_start, parent_unknown, account, account_unknown, actor, session, first_seen)
    VALUES (:pid, :start, :path, :path_truncated, :path_unknown, :name, :name_truncated, :name_unknown,
      :signing_id, :signing_id_truncated, :team_id, :team_id_truncated, :platform, :ad_hoc, :validity,
      :signing_unknown, :signing_none, :parent_pid, :parent_start, :parent_unknown, :account, :account_unknown,
      :actor, :session, :first_seen)
    """

    static let processSeen = """
    UPDATE process SET first_seen = :first_seen WHERE id = :id AND first_seen > :first_seen
    """

    static let processPathLearn = """
    UPDATE process SET path = :path, path_truncated = :path_truncated, path_unknown = NULL
    WHERE id = :id AND path_unknown IN (1, 2)
    """

    static let processNameLearn = """
    UPDATE process SET name = :name, name_truncated = :name_truncated, name_unknown = NULL
    WHERE id = :id AND name_unknown IN (1, 2)
    """

    /// That nobody signed the program is an answer too, and no later word changes it. There is no identifier then, so
    /// what is written has the reason for that.
    static let processSigningLearn = """
    UPDATE process SET signing_id = :signing_id, signing_id_truncated = :signing_id_truncated, team_id = :team_id,
      team_id_truncated = :team_id_truncated, platform = :platform, ad_hoc = :ad_hoc, validity = :validity,
      signing_unknown = :signing_unknown, signing_none = :signing_none
    WHERE id = :id AND signing_unknown IN (1, 2) AND signing_none = 0
    """

    static let processParentLearn = """
    UPDATE process SET parent_pid = :parent_pid, parent_start = :parent_start, parent_unknown = NULL
    WHERE id = :id AND parent_unknown IN (1, 2)
    """

    static let processAccountLearn = """
    UPDATE process SET account = :account, account_unknown = NULL WHERE id = :id AND account_unknown IN (1, 2)
    """

    static let processReattribute = "UPDATE process SET actor = :actor, session = :session WHERE id = :id"

    /// The exit of a stored process, once: only an exact one replaces one that was not.
    static let processExit = """
    UPDATE process SET exit_time = max(:time, first_seen),
      exit_exact = CASE WHEN :time < first_seen THEN 0 ELSE :exact END
    WHERE pid = :pid AND start = :start AND (exit_time IS NULL OR (exit_exact = 0 AND :exact = 1))
    """

    // MARK: - Destinations

    static let destinationFind = "SELECT id FROM destination WHERE key = :key"

    static let destinationInsert = """
    INSERT INTO destination (key, first_seen, last_seen) VALUES (:key, :first_seen, :last_seen)
    """

    /// Never destination 1, whose times stay those the migration wrote.
    static let destinationSeen = """
    UPDATE destination SET first_seen = min(first_seen, :first_seen), last_seen = max(last_seen, :last_seen)
    WHERE id = :id AND id <> 1 AND (first_seen > :first_seen OR last_seen < :last_seen)
    """

    // MARK: - Gaps and coverage

    static let flowGapStore = """
    INSERT INTO flow_gap (source, stream, start, finish, reason) VALUES (:source, :stream, :start, :finish, :reason)
    ON CONFLICT (source, stream, start, reason) DO UPDATE SET finish = max(finish, excluded.finish)
    """

    /// A minute read twice keeps its latest reading, but the longest interval, and the highest of its highest counts.
    static let coverageStore = """
    INSERT INTO flow_coverage (run, minute, interval_ms, state, unreadable, unreadable_unknown, unreadable_max,
      over_limit, over_limit_unknown, over_limit_max, processes_over_limit, processes_over_limit_unknown)
    VALUES (:run, :minute, :interval_ms, :state, :unreadable, :unreadable_unknown, :unreadable_max,
      :over_limit, :over_limit_unknown, :over_limit_max, :processes_over_limit, :processes_over_limit_unknown)
    ON CONFLICT (run, minute) DO UPDATE SET
      interval_ms = max(ifnull(interval_ms, excluded.interval_ms), ifnull(excluded.interval_ms, interval_ms)),
      state = excluded.state,
      unreadable = excluded.unreadable, unreadable_unknown = excluded.unreadable_unknown,
      unreadable_max = max(ifnull(unreadable_max, excluded.unreadable_max),
        ifnull(excluded.unreadable_max, unreadable_max)),
      over_limit = excluded.over_limit, over_limit_unknown = excluded.over_limit_unknown,
      over_limit_max = max(ifnull(over_limit_max, excluded.over_limit_max),
        ifnull(excluded.over_limit_max, over_limit_max)),
      processes_over_limit = excluded.processes_over_limit,
      processes_over_limit_unknown = excluded.processes_over_limit_unknown
    """
}
