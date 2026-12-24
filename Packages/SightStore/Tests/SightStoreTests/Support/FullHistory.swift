// SPDX-License-Identifier: Apache-2.0

import GRDB
@testable import SightStore

/// A history as large as it gets, made up for measuring: 400 days of sessions, runs and coverage, a year of hours, and
/// 30 days of 100,000 connections each or some times as many, with their minutes, processes and places. That is far
/// more than spike S7 counted, and is meant to be: it makes a file of about 1 GB for each 100,000 a day.
///
/// The rows are written by SQL straight into the tables, since the store itself would take hours for them.
struct FullHistory {
    /// The second the history ends at.
    static let end = 400.0 * 86400

    /// Who makes the connections outside the sessions, three in ten of all.
    enum Others {
        case apps
        /// One app alone, or macOS alone. A year of its hours is there too.
        case oneApp, system
    }

    /// How many times 100,000 connections a day has.
    let times: Int

    var others = Others.apps

    func write(into flows: FlowsDatabase) throws {
        var configuration = Configuration()
        configuration.foreignKeysEnabled = false
        configuration.prepareDatabase { connection in
            try connection.execute(sql: "PRAGMA synchronous = OFF; PRAGMA cache_size = -2000000")
        }
        let path = flows.database.url.path(percentEncoded: false)
        let queue = try DatabaseQueue(path: path, configuration: configuration)
        defer { try? queue.close() }
        for statement in [Self.runs, Self.actors, Self.sessions] {
            try queue.write { try $0.execute(sql: statement, arguments: ["times": times]) }
        }
        let apps = others == .apps ? 55 : 1
        try queue.write { try $0.execute(sql: Self.processes, arguments: ["times": times, "apps": apps]) }
        for statement in [Self.destinations, Self.connections] {
            try queue.write { try $0.execute(sql: statement, arguments: ["times": times]) }
        }
        for statement in [Self.contacts, Self.minutes] {
            try queue.write { try $0.execute(sql: statement) }
        }
        try queue.write { try $0.execute(sql: Self.hours, arguments: ["times": times]) }
        if others != .apps {
            try queue.write { try $0.execute(sql: Self.hoursOfOne, arguments: ["times": times]) }
        }
        if others == .system {
            try queue.write { try $0.execute(sql: Self.system) }
        }
        try queue.write { try $0.execute(sql: Self.progress) }
        try queue.writeWithoutTransaction { _ = try $0.checkpoint(.truncate) }
    }

    // MARK: - The rows

    /// One a day, with a minute of coverage for each minute of it.
    private static let runs = """
    WITH RECURSIVE n (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 400 AND :times > 0)
    INSERT INTO flow_run (id, source, started, read_through, ended, stream_offset, offset_settled, scope,
      cov_existence, cov_process, cov_remote, cov_host, cov_bytes, cov_start_end, cov_direction, name_sources,
      can_enforce)
    SELECT i, 0, (i - 1) * 86400.0, i * 86400.0, i * 86400.0, 0, 1, 0, 1, 1, 1, 3, 3, 1, 2, 0, 0 FROM n
    """

    /// Five agents and 55 apps.
    private static let actors = """
    WITH RECURSIVE n (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 60 AND :times > 0)
    INSERT INTO actor (id, uuid, kind, key_kind, key, key_truncated, name, first_seen, last_seen)
    SELECT i, randomblob(16), i <= 5, i > 5, CAST('/Applications/Example ' || i || '.app' AS BLOB), 0,
      'Example ' || i, 0, 34560000 FROM n
    """

    /// 200 a day, fifty minutes each, of 50 programs: ten to an agent.
    private static let sessions = """
    WITH RECURSIVE n (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 80000 * :times)
    INSERT INTO session (id, uuid, actor, root_pid, root_start, agent_key, rule, kind, chain_complete, project_none,
      host_none, first_seen, first_seen_is_start, end_last_seen, end_found_gone, end_exact, root_path,
      root_path_unknown, root_signing_id, root_team_id, root_platform, root_ad_hoc, root_validity, root_signing_unknown)
    SELECT i, randomblob(16), 1 + i % 5, i % 90000, i, 'example-agent-' || (i % 5), 0, 0, 1, 1, 1,
      i * 432.0 / :times, 1, i * 432.0 / :times + 3000, i * 432.0 / :times + 3000, 0,
      '/opt/example/agents/' || (i % 50) || '/bin/agent', NULL, 'com.example.agent-' || (i % 50), 'EXAMPLE123', 0, 0, 3,
      NULL
    FROM n
    """

    /// 20,000 a day of 300 programs, seven in ten of them inside a session.
    private static let processes = """
    WITH RECURSIVE n (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 600000 * :times),
      placed (i, session) AS (SELECT i, CASE WHEN i % 10 < 7 THEN 74000 * :times + i / 100 END FROM n)
    INSERT INTO process (id, pid, start, path, name, signing_id, team_id, platform, ad_hoc, validity, parent_pid,
      parent_start, account, actor, session, first_seen)
    SELECT i, i % 90000, i, '/usr/local/libexec/example/tool-' || (i % 300), 'tool-' || (i % 300),
      'com.example.tool-' || (i % 300), 'EXAMPLE123', 0, 0, 3, 1, 1, 0,
      CASE WHEN session IS NULL THEN 6 + i % :apps ELSE 1 + session % 5 END, session, 31968000 + i * 4.32 / :times
    FROM placed
    """

    /// 60,000 places, as many times over: every connection is to one of them.
    private static let destinations = """
    WITH RECURSIVE n (i) AS (SELECT 2 UNION ALL SELECT i + 1 FROM n WHERE i < 60000 * :times)
    INSERT INTO destination (id, key, first_seen, last_seen)
    SELECT i, unhex(printf('01%08X', (i * 2654435761) % 4294967296)), 31968000, 34560000 FROM n
    """

    /// Five to a process, each found open once and 40 seconds later found gone.
    private static let connections = """
    WITH RECURSIVE n (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 3000000 * :times),
      seen (i, process, at) AS (SELECT i, 1 + (i - 1) / 5, 31968000 + i * 0.864 / :times FROM n)
    INSERT INTO flow (id, connection, run, process, actor, session, strength, chain_complete, root_running, join_flags,
      tool, transport, local_address, local_port, remote_address, remote_port, direction, host_unknown, destination,
      bytes_unknown, first_seen, first_seen_is_start, last_seen, end_time, end_exact, end_in_gap, new_for_actor,
      new_for_mac, sighted, rev)
    SELECT seen.i, randomblob(16), min(1 + CAST(at / 86400 AS INTEGER), 400), process.id, process.actor,
      process.session, 0, CASE WHEN process.session IS NOT NULL THEN 1 END,
      CASE WHEN process.session IS NOT NULL THEN 1 END, 0, 0, 0, randomblob(4), 50000 + seen.i % 10000, randomblob(4),
      443, 0, 1, 2 + abs(random()) % (60000 * :times - 1), 1, at, 0, at + 35, at + 40, 0, 0, 0, 0, 1, seen.i
    FROM seen CROSS JOIN process ON process.id = seen.process
    """

    private static let contacts = """
    INSERT INTO contact (actor, destination, first_seen, last_seen)
    SELECT actor, destination, min(first_seen), max(last_seen) FROM flow GROUP BY actor, destination
    """

    private static let minutes = """
    INSERT INTO flow_minute (minute, source, actor, session, destination, connections, exact_starts, ended,
      bytes_known, bytes_unknown)
    SELECT CAST(first_seen / 60 AS INTEGER) * 60, 0, actor, session, destination, count(*), 0, count(*), 0, count(*)
    FROM flow GROUP BY 1, actor, session, destination;
    WITH RECURSIVE n (i) AS (SELECT 0 UNION ALL SELECT i + 1 FROM n WHERE i < 400 * 1440 - 1)
    INSERT INTO flow_coverage (run, minute, interval_ms, state, unreadable, unreadable_max, over_limit, over_limit_max,
      processes_over_limit)
    SELECT 1 + i / 1440, i * 60, 5000, 0, 0, 0, 0, 0, 0 FROM n
    """

    /// A hundred rows for each hour of the last 370 days, as many times over: seven sessions and three apps, with ten
    /// services each.
    private static let hours = """
    WITH RECURSIVE hour (at) AS (SELECT 720 UNION ALL SELECT at + 1 FROM hour WHERE at < 9599),
      who (i) AS (SELECT 0 UNION ALL SELECT i + 1 FROM who WHERE i < 10 * :times - 1),
      service (i) AS (SELECT 0 UNION ALL SELECT i + 1 FROM service WHERE i < 9),
      placed (hour, i, session, service) AS (SELECT at * 3600, who.i,
        CASE WHEN who.i < 7 * :times THEN CAST(at * 3600 * :times / 432 AS INTEGER) + who.i END,
        'example-svc-' || service.i FROM hour, who, service)
    INSERT INTO flow_hour (hour, source, actor, session, class, service_key, connections, exact_starts, ended,
      bytes_known, bytes_unknown)
    SELECT hour, 0, CASE WHEN session IS NULL THEN 6 + i ELSE 1 + session % 5 END, session, 2, service, 40, 0, 40, 0, 40
    FROM placed
    """

    /// One app's hours are the first app's, which makes every connection outside the sessions.
    private static let hoursOfOne = "UPDATE flow_hour SET actor = 6 WHERE session IS NULL AND actor = 6 + 7 * :times"

    private static let system = "UPDATE actor SET kind = 3, key_kind = 3, key = x'', name = NULL WHERE id = 6"

    private static let progress = """
    UPDATE flow_progress
    SET next_rev = (SELECT max(rev) + 1 FROM flow), rolled_through_rev = (SELECT max(rev) FROM flow)
    """
}
