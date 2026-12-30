CREATE INDEX contact_destination ON contact (destination);

CREATE INDEX flow_actor_first_seen ON flow (actor, first_seen);

CREATE INDEX flow_destination_first_seen ON flow (destination, first_seen);

CREATE INDEX flow_first_seen ON flow (first_seen);

CREATE UNIQUE INDEX flow_hour_key
  ON flow_hour (hour, source, actor, ifnull(session, -1), class, ifnull(service_key, ''));

CREATE INDEX flow_minute_destination ON flow_minute (destination) WHERE destination IS NOT NULL;

CREATE UNIQUE INDEX flow_minute_key
  ON flow_minute (minute, source, actor, ifnull(session, -1), ifnull(destination, -1));

CREATE UNIQUE INDEX flow_open_connection ON flow (connection) WHERE end_time IS NULL;

CREATE INDEX flow_process ON flow (process) WHERE process IS NOT NULL;

CREATE UNIQUE INDEX flow_rev ON flow (rev);

CREATE INDEX flow_session_first_seen ON flow (session, first_seen) WHERE session IS NOT NULL;

CREATE UNIQUE INDEX persons_browser_signed ON persons_browser (place, team_id, signing_id);

CREATE UNIQUE INDEX persons_browser_unsigned ON persons_browser (place) WHERE team_id IS NULL;

CREATE TABLE actor (
  id INTEGER PRIMARY KEY,
  uuid BLOB NOT NULL UNIQUE CONSTRAINT uuid_shape CHECK (length(uuid) = 16),
  kind INTEGER NOT NULL CONSTRAINT kind_code CHECK (kind IN (0, 1, 2, 3, 4, 5, 6)),
  key_kind INTEGER NOT NULL CONSTRAINT key_kind_code CHECK (key_kind IN (0, 1, 2, 3, 4)),
  key BLOB NOT NULL,
  key_truncated INTEGER NOT NULL CONSTRAINT key_truncated_flag CHECK (key_truncated IN (0, 1)),
  name TEXT,
  name_truncated INTEGER NOT NULL DEFAULT 0 CONSTRAINT name_truncated_flag CHECK (name_truncated IN (0, 1)),
  first_seen REAL NOT NULL,
  last_seen REAL NOT NULL,
  CONSTRAINT key_fits_kind CHECK (CASE key_kind
    WHEN 0 THEN key_truncated = 0
    WHEN 3 THEN length(key) = 0 AND key_truncated = 0
    WHEN 4 THEN key IN (x'01', x'02') AND key_truncated = 0
    ELSE 1 END),
  CONSTRAINT kind_fits_key CHECK (CASE key_kind
    WHEN 0 THEN kind IN (1, 2)
    WHEN 1 THEN kind IN (0, 4)
    WHEN 2 THEN kind IN (5, 4)
    WHEN 3 THEN kind = 3
    WHEN 4 THEN kind = 6 END),
  CONSTRAINT no_name_for_system_or_not_known CHECK (key_kind NOT IN (3, 4) OR name IS NULL),
  CONSTRAINT name_truncated_with_name CHECK (name IS NOT NULL OR name_truncated = 0),
  CONSTRAINT last_seen_after_first CHECK (last_seen >= first_seen),
  UNIQUE (key_kind, key, key_truncated)
) STRICT;

CREATE TABLE contact (
  actor INTEGER NOT NULL REFERENCES actor (id),
  destination INTEGER NOT NULL REFERENCES destination (id),
  first_seen REAL NOT NULL,
  last_seen REAL NOT NULL,
  CONSTRAINT not_for_not_kept CHECK (destination <> 1),
  CONSTRAINT last_seen_after_first CHECK (last_seen >= first_seen),
  PRIMARY KEY (actor, destination)
) STRICT, WITHOUT ROWID;

CREATE TABLE destination (
  id INTEGER PRIMARY KEY CONSTRAINT id_positive CHECK (id >= 1),
  key BLOB NOT NULL UNIQUE,
  first_seen REAL NOT NULL,
  last_seen REAL NOT NULL,
  CONSTRAINT key_shape CHECK (CASE substr(key, 1, 1)
    WHEN x'01' THEN length(key) IN (5, 17)
    WHEN x'02' THEN length(key) = 3
    WHEN x'03' THEN length(key) >= 2
    WHEN x'04' THEN length(key) = 1
    ELSE 0 END),
  CONSTRAINT address_not_ipv4_mapped CHECK (NOT (substr(key, 1, 1) = x'01' AND length(key) = 17
    AND substr(key, 2, 12) = x'00000000000000000000FFFF')),
  CONSTRAINT not_kept_is_id_1 CHECK ((id = 1) = (key = x'04')),
  CONSTRAINT last_seen_after_first CHECK (last_seen >= first_seen)
) STRICT;

CREATE TABLE flow (
  id INTEGER PRIMARY KEY,
  connection BLOB NOT NULL CONSTRAINT connection_shape CHECK (length(connection) = 16),
  run INTEGER NOT NULL REFERENCES flow_run (id),
  process INTEGER REFERENCES process (id),
  process_unknown INTEGER CONSTRAINT process_unknown_code CHECK (process_unknown IN (1, 2, 3)),
  actor INTEGER NOT NULL REFERENCES actor (id),
  session INTEGER REFERENCES session (id),
  strength INTEGER NOT NULL CONSTRAINT strength_code CHECK (strength IN (0, 1, 2, 3)),
  chain_complete INTEGER CONSTRAINT chain_complete_flag CHECK (chain_complete IN (0, 1)),
  root_running INTEGER CONSTRAINT root_running_flag CHECK (root_running IN (0, 1)),
  root_running_unknown INTEGER CONSTRAINT root_running_unknown_code CHECK (root_running_unknown IN (1, 2, 3)),
  join_flags INTEGER NOT NULL CONSTRAINT join_flags_bits CHECK ((join_flags & 31) = join_flags),
  tool INTEGER NOT NULL CONSTRAINT tool_code CHECK (tool IN (0, 1, 2)),
  tool_unknown INTEGER CONSTRAINT tool_unknown_code CHECK (tool_unknown IN (1, 2, 3)),
  transport INTEGER NOT NULL CONSTRAINT transport_code CHECK (transport BETWEEN 0 AND 7),
  local_address BLOB CONSTRAINT local_address_shape CHECK (length(local_address) IN (4, 16)),
  local_port INTEGER CONSTRAINT local_port_range CHECK (local_port BETWEEN 0 AND 65535),
  local_unknown INTEGER CONSTRAINT local_unknown_code CHECK (local_unknown IN (1, 2, 3)),
  remote_address BLOB CONSTRAINT remote_address_shape CHECK (length(remote_address) IN (4, 16)),
  remote_port INTEGER CONSTRAINT remote_port_range CHECK (remote_port BETWEEN 0 AND 65535),
  remote_unknown INTEGER CONSTRAINT remote_unknown_code CHECK (remote_unknown IN (1, 2, 3)),
  direction INTEGER CONSTRAINT direction_code CHECK (direction IN (0, 1)),
  direction_unknown INTEGER CONSTRAINT direction_unknown_code CHECK (direction_unknown IN (1, 2, 3)),
  host TEXT,
  host_truncated INTEGER NOT NULL DEFAULT 0 CONSTRAINT host_truncated_flag CHECK (host_truncated IN (0, 1)),
  host_source INTEGER CONSTRAINT host_source_code CHECK (host_source BETWEEN 0 AND 7),
  host_unknown INTEGER CONSTRAINT host_unknown_code CHECK (host_unknown IN (1, 2, 3)),
  destination INTEGER REFERENCES destination (id),
  destination_unknown INTEGER CONSTRAINT destination_unknown_code CHECK (destination_unknown IN (1, 2)),
  bytes_sent INTEGER CONSTRAINT bytes_sent_range CHECK (bytes_sent >= 0),
  bytes_received INTEGER CONSTRAINT bytes_received_range CHECK (bytes_received >= 0),
  bytes_unknown INTEGER CONSTRAINT bytes_unknown_code CHECK (bytes_unknown IN (1, 2, 3)),
  first_seen REAL NOT NULL,
  first_seen_is_start INTEGER NOT NULL CONSTRAINT first_seen_is_start_flag CHECK (first_seen_is_start IN (0, 1)),
  last_seen REAL NOT NULL,
  end_time REAL,
  end_exact INTEGER CONSTRAINT end_exact_flag CHECK (end_exact IN (0, 1)),
  end_in_gap INTEGER CONSTRAINT end_in_gap_flag CHECK (end_in_gap IN (0, 1)),
  new_for_actor INTEGER CONSTRAINT new_for_actor_flag CHECK (new_for_actor IN (0, 1)),
  new_for_actor_unknown INTEGER CONSTRAINT new_for_actor_unknown_code CHECK (new_for_actor_unknown IN (1, 2, 3)),
  new_for_mac INTEGER CONSTRAINT new_for_mac_flag CHECK (new_for_mac IN (0, 1)),
  new_for_mac_unknown INTEGER CONSTRAINT new_for_mac_unknown_code CHECK (new_for_mac_unknown IN (1, 2, 3)),
  sighted INTEGER CONSTRAINT sighted_flag CHECK (sighted IN (0, 1)),
  rev INTEGER NOT NULL CONSTRAINT rev_range CHECK (rev >= 1),
  CONSTRAINT process_known_or_reason CHECK ((process_unknown IS NULL) = (process IS NOT NULL)),
  CONSTRAINT remembered_has_session CHECK (strength <> 1 OR session IS NOT NULL),
  CONSTRAINT not_provisional_and_revised CHECK ((join_flags & 17) <> 17),
  CONSTRAINT lost_session_has_none CHECK ((join_flags & 8) = 0 OR session IS NULL),
  CONSTRAINT chain_with_session CHECK ((chain_complete IS NULL) = (session IS NULL)),
  CONSTRAINT root_running_with_session CHECK (CASE WHEN session IS NULL
    THEN root_running IS NULL AND root_running_unknown IS NULL
    ELSE (root_running_unknown IS NULL) = (root_running IS NOT NULL) END),
  CONSTRAINT tool_unknown_when_not_known CHECK ((tool_unknown IS NOT NULL) = (tool = 2)),
  CONSTRAINT tool_named_has_process CHECK (tool <> 1 OR process IS NOT NULL),
  CONSTRAINT local_known_or_reason CHECK ((local_unknown IS NULL) = (local_address IS NOT NULL)),
  CONSTRAINT local_whole CHECK ((local_port IS NULL) = (local_address IS NULL)),
  CONSTRAINT remote_known_or_reason CHECK ((remote_unknown IS NULL) = (remote_address IS NOT NULL)),
  CONSTRAINT remote_whole CHECK ((remote_port IS NULL) = (remote_address IS NULL)),
  CONSTRAINT direction_known_or_reason CHECK ((direction_unknown IS NULL) = (direction IS NOT NULL)),
  CONSTRAINT host_known_or_reason CHECK ((host_unknown IS NULL) = (host IS NOT NULL)),
  CONSTRAINT host_whole CHECK ((host_source IS NULL) = (host IS NULL)),
  CONSTRAINT host_truncated_with_host CHECK (host IS NOT NULL OR host_truncated = 0),
  CONSTRAINT destination_known_or_reason CHECK ((destination_unknown IS NULL) = (destination IS NOT NULL)),
  CONSTRAINT bytes_known_or_reason CHECK ((bytes_unknown IS NULL) = (bytes_sent IS NOT NULL)),
  CONSTRAINT bytes_whole CHECK ((bytes_received IS NULL) = (bytes_sent IS NULL)),
  CONSTRAINT last_seen_after_first CHECK (last_seen >= first_seen),
  CONSTRAINT end_after_last_seen CHECK (end_time >= last_seen),
  CONSTRAINT end_whole
    CHECK ((end_exact IS NULL) = (end_time IS NULL) AND (end_in_gap IS NULL) = (end_time IS NULL)),
  CONSTRAINT end_in_gap_inexact_without_bytes
    CHECK (end_in_gap IS NOT 1 OR (end_exact = 0 AND bytes_sent IS NULL AND bytes_received IS NULL)),
  CONSTRAINT end_in_gap_bytes_reason CHECK (end_in_gap IS NOT 1 OR bytes_unknown IN (1, 2)),
  CONSTRAINT new_for_actor_known_or_reason CHECK ((new_for_actor_unknown IS NULL) = (new_for_actor IS NOT NULL)),
  CONSTRAINT new_for_mac_known_or_reason CHECK ((new_for_mac_unknown IS NULL) = (new_for_mac IS NOT NULL)),
  CONSTRAINT new_for_mac_is_new_for_actor CHECK (NOT (new_for_mac = 1 AND new_for_actor = 0)),
  CONSTRAINT far_end_not_kept_whole CHECK ((remote_unknown IS 3) = (host_unknown IS 3)
    AND (remote_unknown IS 3) = (local_unknown IS 3)
    AND (remote_unknown IS 3) = (new_for_actor_unknown IS 3)
    AND (remote_unknown IS 3) = (new_for_mac_unknown IS 3)),
  CONSTRAINT far_end_not_kept_destination CHECK ((remote_unknown IS 3) = (destination IS 1))
) STRICT;

CREATE TABLE flow_coverage (
  run INTEGER NOT NULL REFERENCES flow_run (id),
  minute INTEGER NOT NULL CONSTRAINT minute_whole CHECK (minute % 60 = 0),
  interval_ms INTEGER CONSTRAINT interval_positive CHECK (interval_ms > 0),
  state INTEGER NOT NULL CONSTRAINT state_code CHECK (state BETWEEN 0 AND 7),
  unreadable INTEGER CONSTRAINT unreadable_range CHECK (unreadable >= 0),
  unreadable_unknown INTEGER CONSTRAINT unreadable_unknown_code CHECK (unreadable_unknown IN (1, 2, 3)),
  unreadable_max INTEGER CONSTRAINT unreadable_max_range CHECK (unreadable_max >= 0),
  over_limit INTEGER CONSTRAINT over_limit_range CHECK (over_limit >= 0),
  over_limit_unknown INTEGER CONSTRAINT over_limit_unknown_code CHECK (over_limit_unknown IN (1, 2, 3)),
  over_limit_max INTEGER CONSTRAINT over_limit_max_range CHECK (over_limit_max >= 0),
  processes_over_limit INTEGER CONSTRAINT processes_over_limit_range CHECK (processes_over_limit >= 0),
  processes_over_limit_unknown INTEGER
    CONSTRAINT processes_over_limit_unknown_code CHECK (processes_over_limit_unknown IN (1, 2, 3)),
  CONSTRAINT unreadable_known_or_reason CHECK ((unreadable_unknown IS NULL) = (unreadable IS NOT NULL)),
  CONSTRAINT unreadable_max_covers
    CHECK (unreadable IS NULL OR (unreadable_max IS NOT NULL AND unreadable_max >= unreadable)),
  CONSTRAINT over_limit_known_or_reason CHECK ((over_limit_unknown IS NULL) = (over_limit IS NOT NULL)),
  CONSTRAINT over_limit_max_covers
    CHECK (over_limit IS NULL OR (over_limit_max IS NOT NULL AND over_limit_max >= over_limit)),
  CONSTRAINT processes_over_limit_known_or_reason
    CHECK ((processes_over_limit_unknown IS NULL) = (processes_over_limit IS NOT NULL)),
  PRIMARY KEY (run, minute)
) STRICT, WITHOUT ROWID;

CREATE TABLE flow_gap (
  source INTEGER NOT NULL CONSTRAINT source_code CHECK (source IN (0, 1, 2)),
  stream INTEGER NOT NULL CONSTRAINT stream_code CHECK (stream IN (0, 1)),
  start REAL NOT NULL,
  finish REAL NOT NULL,
  reason INTEGER NOT NULL CONSTRAINT reason_code CHECK (reason BETWEEN 0 AND 15),
  CONSTRAINT finish_after_start CHECK (finish >= start),
  PRIMARY KEY (source, stream, start, reason)
) STRICT, WITHOUT ROWID;

CREATE TABLE flow_hour (
  hour INTEGER NOT NULL CONSTRAINT hour_whole CHECK (hour % 3600 = 0),
  source INTEGER NOT NULL CONSTRAINT source_code CHECK (source IN (0, 1, 2)),
  actor INTEGER NOT NULL REFERENCES actor (id),
  session INTEGER REFERENCES session (id),
  class INTEGER NOT NULL CONSTRAINT class_code CHECK (class BETWEEN 0 AND 15),
  service_key TEXT CONSTRAINT service_key_shape
    CHECK (length(CAST(service_key AS BLOB)) BETWEEN 1 AND 64 AND service_key NOT GLOB '*[^a-z0-9-]*'),
  connections INTEGER NOT NULL CONSTRAINT connections_range CHECK (connections >= 1),
  exact_starts INTEGER NOT NULL,
  ended INTEGER NOT NULL,
  bytes_sent INTEGER CONSTRAINT bytes_sent_range CHECK (bytes_sent >= 0),
  bytes_received INTEGER CONSTRAINT bytes_received_range CHECK (bytes_received >= 0),
  bytes_known INTEGER NOT NULL CONSTRAINT bytes_known_range CHECK (bytes_known >= 0),
  bytes_unknown INTEGER NOT NULL CONSTRAINT bytes_unknown_range CHECK (bytes_unknown >= 0),
  CONSTRAINT service_key_for_service CHECK ((service_key IS NOT NULL) = (class = 2)),
  CONSTRAINT exact_starts_range CHECK (exact_starts BETWEEN 0 AND connections),
  CONSTRAINT ended_range CHECK (ended BETWEEN 0 AND connections),
  CONSTRAINT bytes_when_known CHECK ((bytes_known = 0) = (bytes_sent IS NULL)),
  CONSTRAINT bytes_whole CHECK ((bytes_received IS NULL) = (bytes_sent IS NULL)),
  CONSTRAINT bytes_counted CHECK (bytes_known + bytes_unknown = connections)
) STRICT;

CREATE TABLE flow_minute (
  minute INTEGER NOT NULL CONSTRAINT minute_whole CHECK (minute % 60 = 0),
  source INTEGER NOT NULL CONSTRAINT source_code CHECK (source IN (0, 1, 2)),
  actor INTEGER NOT NULL REFERENCES actor (id),
  session INTEGER REFERENCES session (id),
  destination INTEGER REFERENCES destination (id),
  connections INTEGER NOT NULL CONSTRAINT connections_range CHECK (connections >= 1),
  exact_starts INTEGER NOT NULL,
  ended INTEGER NOT NULL,
  bytes_sent INTEGER CONSTRAINT bytes_sent_range CHECK (bytes_sent >= 0),
  bytes_received INTEGER CONSTRAINT bytes_received_range CHECK (bytes_received >= 0),
  bytes_known INTEGER NOT NULL CONSTRAINT bytes_known_range CHECK (bytes_known >= 0),
  bytes_unknown INTEGER NOT NULL CONSTRAINT bytes_unknown_range CHECK (bytes_unknown >= 0),
  CONSTRAINT exact_starts_range CHECK (exact_starts BETWEEN 0 AND connections),
  CONSTRAINT ended_range CHECK (ended BETWEEN 0 AND connections),
  CONSTRAINT bytes_when_known CHECK ((bytes_known = 0) = (bytes_sent IS NULL)),
  CONSTRAINT bytes_whole CHECK ((bytes_received IS NULL) = (bytes_sent IS NULL)),
  CONSTRAINT bytes_counted CHECK (bytes_known + bytes_unknown = connections)
) STRICT;

CREATE TABLE flow_progress (
  id INTEGER PRIMARY KEY CONSTRAINT one_row CHECK (id = 1),
  next_rev INTEGER NOT NULL DEFAULT 1 CONSTRAINT next_rev_range CHECK (next_rev >= 1),
  rolled_through_rev INTEGER,
  retained_on INTEGER,
  retention_reference REAL,
  contacts_since REAL,
  erased_at REAL,
  CONSTRAINT rolled_before_next CHECK (rolled_through_rev >= 0 AND rolled_through_rev < next_rev)
) STRICT;

CREATE TABLE flow_run (
  id INTEGER PRIMARY KEY,
  source INTEGER NOT NULL CONSTRAINT source_code CHECK (source IN (0, 1, 2)),
  started REAL NOT NULL,
  read_through REAL NOT NULL,
  latest_look REAL,
  ended REAL,
  stream_offset REAL NOT NULL,
  offset_settled INTEGER NOT NULL CONSTRAINT offset_settled_flag CHECK (offset_settled IN (0, 1)),
  scope INTEGER NOT NULL CONSTRAINT scope_code CHECK (scope IN (0, 1)),
  cov_existence INTEGER NOT NULL CONSTRAINT cov_existence_code CHECK (cov_existence IN (0, 1, 2, 3)),
  cov_process INTEGER NOT NULL CONSTRAINT cov_process_code CHECK (cov_process IN (0, 1, 2, 3)),
  cov_remote INTEGER NOT NULL CONSTRAINT cov_remote_code CHECK (cov_remote IN (0, 1, 2, 3)),
  cov_host INTEGER NOT NULL CONSTRAINT cov_host_code CHECK (cov_host IN (0, 1, 2, 3)),
  cov_bytes INTEGER NOT NULL CONSTRAINT cov_bytes_code CHECK (cov_bytes IN (0, 1, 2, 3)),
  cov_start_end INTEGER NOT NULL CONSTRAINT cov_start_end_code CHECK (cov_start_end IN (0, 1, 2, 3)),
  cov_direction INTEGER NOT NULL CONSTRAINT cov_direction_code CHECK (cov_direction IN (0, 1, 2, 3)),
  name_sources INTEGER NOT NULL CONSTRAINT name_sources_bits CHECK ((name_sources & 255) = name_sources),
  can_enforce INTEGER NOT NULL CONSTRAINT can_enforce_flag CHECK (can_enforce IN (0, 1)),
  CONSTRAINT read_through_after_start CHECK (read_through >= started),
  CONSTRAINT latest_look_after_start CHECK (latest_look IS NULL OR latest_look >= started),
  CONSTRAINT end_after_start CHECK (ended >= started)
) STRICT;

CREATE TABLE metric_15m (
  series INTEGER NOT NULL REFERENCES metric_series (id),
  start INTEGER NOT NULL,
  mean REAL, lowest REAL, highest REAL, latest REAL,
  minutes INTEGER NOT NULL CHECK (minutes BETWEEN 0 AND 15),
  unknown_minutes INTEGER NOT NULL CHECK (unknown_minutes BETWEEN 0 AND 15),
  quiet_minutes INTEGER NOT NULL CHECK (quiet_minutes BETWEEN 0 AND 15),
  CHECK ((minutes = 0) = (mean IS NULL)),
  PRIMARY KEY (series, start)
) WITHOUT ROWID;

CREATE TABLE metric_1h (
  series INTEGER NOT NULL REFERENCES metric_series (id),
  start INTEGER NOT NULL,
  mean REAL, lowest REAL, highest REAL, latest REAL,
  minutes INTEGER NOT NULL CHECK (minutes BETWEEN 0 AND 60),
  unknown_minutes INTEGER NOT NULL CHECK (unknown_minutes BETWEEN 0 AND 60),
  quiet_minutes INTEGER NOT NULL CHECK (quiet_minutes BETWEEN 0 AND 60),
  CHECK ((minutes = 0) = (mean IS NULL)),
  PRIMARY KEY (series, start)
) WITHOUT ROWID;

CREATE TABLE metric_1m (
  series INTEGER NOT NULL REFERENCES metric_series (id),
  start INTEGER NOT NULL,
  mean REAL, lowest REAL, highest REAL, latest REAL,
  readings INTEGER NOT NULL CHECK (readings >= 0),
  unknown INTEGER NOT NULL CHECK (unknown >= 0),
  CHECK ((readings = 0) = (mean IS NULL)),
  PRIMARY KEY (series, start)
) WITHOUT ROWID;

CREATE TABLE metric_1m_recent (
  start INTEGER NOT NULL,
  series INTEGER NOT NULL REFERENCES metric_series (id),
  mean REAL, lowest REAL, highest REAL, latest REAL,
  readings INTEGER NOT NULL CHECK (readings >= 0),
  unknown INTEGER NOT NULL CHECK (unknown >= 0),
  CHECK ((readings = 0) = (mean IS NULL)),
  PRIMARY KEY (start, series)
) WITHOUT ROWID;

CREATE TABLE metric_gap (
  source TEXT NOT NULL,
  start REAL NOT NULL,
  finish REAL NOT NULL CHECK (finish >= start),
  reason TEXT NOT NULL CHECK (reason IN ('notRunning', 'switchedOff', 'fellBehind', 'sourceFailed')),
  PRIMARY KEY (source, start, reason)
) WITHOUT ROWID;

CREATE TABLE metric_progress (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  pulled_through INTEGER,
  moved_through INTEGER,
  downsampled_through INTEGER,
  retained_on INTEGER,
  retention_reference REAL,
  clock_last_store_time REAL,
  clock_skew REAL NOT NULL DEFAULT 0
);

CREATE TABLE metric_series (
  id INTEGER PRIMARY KEY,
  source TEXT NOT NULL,
  name TEXT NOT NULL,
  instance_kind INTEGER NOT NULL CHECK (instance_kind IN (0, 1, 2)),
  instance_index INTEGER NOT NULL DEFAULT 0,
  instance_text TEXT NOT NULL DEFAULT '',
  instance_truncated INTEGER NOT NULL DEFAULT 0 CHECK (instance_truncated IN (0, 1)),
  CHECK (instance_kind = 1 OR instance_index = 0),
  CHECK (instance_kind = 2 OR (instance_text = '' AND instance_truncated = 0)),
  UNIQUE (name, instance_kind, instance_index, instance_text, instance_truncated)
);

CREATE TABLE own_browsers_used (
  id INTEGER PRIMARY KEY CONSTRAINT own_browsers_one CHECK (id = 1),
  sequence INTEGER NOT NULL CONSTRAINT own_browsers_sequence CHECK (sequence >= 1)
) STRICT;

CREATE TABLE persons_browser (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  place TEXT NOT NULL CONSTRAINT browser_place CHECK (length(CAST(place AS BLOB)) BETWEEN 2 AND 4096
    AND substr(CAST(place AS BLOB), 1, 1) = x'2F' AND substr(CAST(place AS BLOB), -1) <> x'2F'
    AND instr(CAST(place AS BLOB), x'00') = 0),
  team_id TEXT CONSTRAINT browser_team CHECK (length(CAST(team_id AS BLOB)) = 10
    AND team_id NOT GLOB '*[^A-Z0-9]*' AND instr(CAST(team_id AS BLOB), x'00') = 0),
  signing_id TEXT CONSTRAINT browser_identifier CHECK (length(CAST(signing_id AS BLOB)) BETWEEN 1 AND 256
    AND signing_id NOT GLOB '*[^A-Za-z0-9._-]*' AND instr(CAST(signing_id AS BLOB), x'00') = 0),
  program TEXT CONSTRAINT browser_program CHECK (length(CAST(program AS BLOB)) BETWEEN 1 AND 4096
    AND instr(CAST(program AS BLOB), x'2F') = 0 AND instr(CAST(program AS BLOB), x'00') = 0),
  name TEXT NOT NULL CONSTRAINT browser_name CHECK (length(CAST(name AS BLOB)) <= 4096),
  ground INTEGER NOT NULL CONSTRAINT browser_ground CHECK (ground IN (0, 1)),
  since REAL NOT NULL,
  CONSTRAINT browser_signature_whole CHECK ((team_id IS NULL) = (signing_id IS NULL)
    AND (program IS NULL) = (signing_id IS NULL))
) STRICT;

CREATE TABLE process (
  id INTEGER PRIMARY KEY,
  pid INTEGER NOT NULL CONSTRAINT pid_range CHECK (pid >= 0),
  start INTEGER NOT NULL,
  path TEXT,
  path_truncated INTEGER NOT NULL DEFAULT 0 CONSTRAINT path_truncated_flag CHECK (path_truncated IN (0, 1)),
  path_unknown INTEGER CONSTRAINT path_unknown_code CHECK (path_unknown IN (1, 2, 3)),
  name TEXT,
  name_truncated INTEGER NOT NULL DEFAULT 0 CONSTRAINT name_truncated_flag CHECK (name_truncated IN (0, 1)),
  name_unknown INTEGER CONSTRAINT name_unknown_code CHECK (name_unknown IN (1, 2, 3)),
  signing_id TEXT,
  signing_id_truncated INTEGER NOT NULL DEFAULT 0
    CONSTRAINT signing_id_truncated_flag CHECK (signing_id_truncated IN (0, 1)),
  team_id TEXT,
  team_id_truncated INTEGER NOT NULL DEFAULT 0
    CONSTRAINT team_id_truncated_flag CHECK (team_id_truncated IN (0, 1)),
  platform INTEGER CONSTRAINT platform_flag CHECK (platform IN (0, 1)),
  ad_hoc INTEGER CONSTRAINT ad_hoc_flag CHECK (ad_hoc IN (0, 1)),
  validity INTEGER CONSTRAINT validity_code CHECK (validity IN (0, 1, 2, 3)),
  signing_unknown INTEGER CONSTRAINT signing_unknown_code CHECK (signing_unknown IN (1, 2, 3)),
  parent_pid INTEGER CONSTRAINT parent_pid_range CHECK (parent_pid >= 0),
  parent_start INTEGER,
  parent_unknown INTEGER CONSTRAINT parent_unknown_code CHECK (parent_unknown IN (1, 2, 3)),
  account INTEGER CONSTRAINT account_code CHECK (account IN (0, 1)),
  account_unknown INTEGER CONSTRAINT account_unknown_code CHECK (account_unknown IN (1, 2, 3)),
  actor INTEGER NOT NULL REFERENCES actor (id),
  session INTEGER REFERENCES session (id),
  first_seen REAL NOT NULL,
  exit_time REAL,
  exit_exact INTEGER CONSTRAINT exit_exact_flag CHECK (exit_exact IN (0, 1)), signing_none INTEGER NOT NULL DEFAULT 0
  CONSTRAINT signing_none_flag CHECK (signing_none IN (0, 1))
  CONSTRAINT signing_none_without_id CHECK (signing_none = 0 OR (signing_id IS NULL AND signing_unknown IS 2)),
  CONSTRAINT path_known_or_reason CHECK ((path_unknown IS NULL) = (path IS NOT NULL)),
  CONSTRAINT path_truncated_with_path CHECK (path IS NOT NULL OR path_truncated = 0),
  CONSTRAINT name_known_or_reason CHECK ((name_unknown IS NULL) = (name IS NOT NULL)),
  CONSTRAINT name_truncated_with_name CHECK (name IS NOT NULL OR name_truncated = 0),
  CONSTRAINT signing_known_or_reason CHECK ((signing_unknown IS NULL) = (signing_id IS NOT NULL)),
  CONSTRAINT signing_whole CHECK ((platform IS NULL) = (signing_id IS NULL)
    AND (ad_hoc IS NULL) = (signing_id IS NULL) AND (validity IS NULL) = (signing_id IS NULL)
    AND (team_id IS NULL OR signing_id IS NOT NULL)),
  CONSTRAINT signing_id_truncated_with_id CHECK (signing_id IS NOT NULL OR signing_id_truncated = 0),
  CONSTRAINT team_id_truncated_with_id CHECK (team_id IS NOT NULL OR team_id_truncated = 0),
  CONSTRAINT parent_known_or_reason CHECK ((parent_unknown IS NULL) = (parent_pid IS NOT NULL)),
  CONSTRAINT parent_whole CHECK ((parent_start IS NULL) = (parent_pid IS NULL)),
  CONSTRAINT account_known_or_reason CHECK ((account_unknown IS NULL) = (account IS NOT NULL)),
  CONSTRAINT exit_whole CHECK ((exit_exact IS NULL) = (exit_time IS NULL)),
  UNIQUE (pid, start)
) STRICT;

CREATE TABLE program_answer (
  team_id TEXT NOT NULL CONSTRAINT answer_team CHECK (length(CAST(team_id AS BLOB)) = 10
    AND team_id NOT GLOB '*[^A-Z0-9]*' AND instr(CAST(team_id AS BLOB), x'00') = 0),
  signing_id TEXT NOT NULL CONSTRAINT answer_identifier CHECK (length(CAST(signing_id AS BLOB)) BETWEEN 1 AND 256
    AND signing_id NOT GLOB '*[^A-Za-z0-9._-]*' AND instr(CAST(signing_id AS BLOB), x'00') = 0),
  said INTEGER NOT NULL CONSTRAINT answer_said CHECK (said IN (0, 1, 2)),
  said_at REAL NOT NULL,
  build TEXT NOT NULL CONSTRAINT answer_build CHECK (length(CAST(build AS BLOB)) BETWEEN 1 AND 32
    AND build NOT GLOB '*[^0-9.]*' AND instr(CAST(build AS BLOB), x'00') = 0),
  CONSTRAINT answer_key PRIMARY KEY (team_id, signing_id)
) STRICT, WITHOUT ROWID;

CREATE TABLE program_answer_debt (
  id INTEGER PRIMARY KEY CONSTRAINT answer_debt_one CHECK (id = 1)
) STRICT;

CREATE TABLE session (
  id INTEGER PRIMARY KEY CONSTRAINT id_positive CHECK (id >= 1),
  uuid BLOB NOT NULL UNIQUE CONSTRAINT uuid_shape CHECK (length(uuid) = 16),
  actor INTEGER NOT NULL REFERENCES actor (id),
  root_pid INTEGER NOT NULL CONSTRAINT root_pid_range CHECK (root_pid >= 0),
  root_start INTEGER NOT NULL,
  agent_key TEXT NOT NULL,
  rule INTEGER NOT NULL CONSTRAINT rule_code CHECK (rule IN (0, 1)),
  kind INTEGER NOT NULL CONSTRAINT kind_code CHECK (kind IN (0, 1)),
  outer INTEGER REFERENCES session (id),
  chain_complete INTEGER NOT NULL CONSTRAINT chain_complete_flag CHECK (chain_complete IN (0, 1)),
  project_uuid BLOB,
  project_path TEXT,
  project_path_truncated INTEGER NOT NULL DEFAULT 0
    CONSTRAINT project_path_truncated_flag CHECK (project_path_truncated IN (0, 1)),
  project_none INTEGER NOT NULL CONSTRAINT project_none_flag CHECK (project_none IN (0, 1)),
  project_unknown INTEGER CONSTRAINT project_unknown_code CHECK (project_unknown IN (1, 2, 3)),
  host_name TEXT,
  host_none INTEGER NOT NULL CONSTRAINT host_none_flag CHECK (host_none IN (0, 1)),
  host_unknown INTEGER CONSTRAINT host_unknown_code CHECK (host_unknown IN (1, 2, 3)),
  first_seen REAL NOT NULL,
  first_seen_is_start INTEGER NOT NULL CONSTRAINT first_seen_is_start_flag CHECK (first_seen_is_start IN (0, 1)),
  end_last_seen REAL,
  end_found_gone REAL,
  end_exact INTEGER CONSTRAINT end_exact_flag CHECK (end_exact IN (0, 1)), root_path TEXT, root_path_truncated INTEGER NOT NULL DEFAULT 0
  CONSTRAINT root_path_truncated_flag CHECK (root_path_truncated IN (0, 1))
  CONSTRAINT root_path_truncated_with_path CHECK (root_path IS NOT NULL OR root_path_truncated = 0), root_path_unknown INTEGER DEFAULT 2
  CONSTRAINT root_path_unknown_code CHECK (root_path_unknown IN (1, 2, 3))
  CONSTRAINT root_path_known_or_reason CHECK ((root_path_unknown IS NULL) = (root_path IS NOT NULL)), root_signing_id TEXT, root_signing_id_truncated INTEGER NOT NULL DEFAULT 0
  CONSTRAINT root_signing_id_truncated_flag CHECK (root_signing_id_truncated IN (0, 1))
  CONSTRAINT root_signing_id_truncated_with_id CHECK (root_signing_id IS NOT NULL OR root_signing_id_truncated = 0), root_team_id TEXT, root_team_id_truncated INTEGER NOT NULL DEFAULT 0
  CONSTRAINT root_team_id_truncated_flag CHECK (root_team_id_truncated IN (0, 1))
  CONSTRAINT root_team_id_truncated_with_id CHECK (root_team_id IS NOT NULL OR root_team_id_truncated = 0), root_platform INTEGER
  CONSTRAINT root_platform_flag CHECK (root_platform IN (0, 1)), root_ad_hoc INTEGER
  CONSTRAINT root_ad_hoc_flag CHECK (root_ad_hoc IN (0, 1)), root_validity INTEGER
  CONSTRAINT root_validity_code CHECK (root_validity IN (0, 1, 2, 3))
  CONSTRAINT root_signing_whole CHECK ((root_platform IS NULL) = (root_signing_id IS NULL)
    AND (root_ad_hoc IS NULL) = (root_signing_id IS NULL) AND (root_validity IS NULL) = (root_signing_id IS NULL)
    AND (root_team_id IS NULL OR root_signing_id IS NOT NULL)), root_signing_unknown INTEGER DEFAULT 2
  CONSTRAINT root_signing_unknown_code CHECK (root_signing_unknown IN (1, 2, 3))
  CONSTRAINT root_signing_known_or_reason CHECK ((root_signing_unknown IS NULL) = (root_signing_id IS NOT NULL)), root_signing_none INTEGER NOT NULL DEFAULT 0
  CONSTRAINT root_signing_none_flag CHECK (root_signing_none IN (0, 1))
  CONSTRAINT root_signing_none_without_id
    CHECK (root_signing_none = 0 OR (root_signing_id IS NULL AND root_signing_unknown IS 2)),
  CONSTRAINT not_own_outer CHECK (outer <> id),
  CONSTRAINT project_uuid_shape CHECK (length(project_uuid) = 16),
  CONSTRAINT project_one_state CHECK ((project_uuid IS NOT NULL OR project_path IS NOT NULL)
    + (project_none <> 0) + (project_unknown IS NOT NULL) = 1),
  CONSTRAINT project_path_truncated_with_path CHECK (project_path IS NOT NULL OR project_path_truncated = 0),
  CONSTRAINT host_one_state CHECK ((host_name IS NOT NULL) + (host_none <> 0) + (host_unknown IS NOT NULL) = 1),
  CONSTRAINT end_whole
    CHECK ((end_found_gone IS NULL) = (end_last_seen IS NULL) AND (end_exact IS NULL) = (end_last_seen IS NULL)),
  CONSTRAINT found_gone_after_last_seen CHECK (end_found_gone >= end_last_seen),
  UNIQUE (root_pid, root_start, agent_key, rule)
) STRICT;
