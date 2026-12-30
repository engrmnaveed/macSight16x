// SPDX-License-Identifier: Apache-2.0

/// The program each agent's session was recognized by, on the session's row (store.md §15.4 and §15.7): the migration
/// that made room for it, what teaches it to a row, and what lets go of its path.
extension StoreSQL {
    /// Migration `flows-2`: where the program is and who signed it, each known or not known for a reason. The rules are
    /// those of the same columns of `process`. `ALTER TABLE` adds no rule of the table's own, so each that names
    /// several columns stands on the last of them. A row from before says that neither fact was reported (reason 2).
    static let flows2 = """
    ALTER TABLE session ADD COLUMN root_path TEXT;
    ALTER TABLE session ADD COLUMN root_path_truncated INTEGER NOT NULL DEFAULT 0
      CONSTRAINT root_path_truncated_flag CHECK (root_path_truncated IN (0, 1))
      CONSTRAINT root_path_truncated_with_path CHECK (root_path IS NOT NULL OR root_path_truncated = 0);
    ALTER TABLE session ADD COLUMN root_path_unknown INTEGER DEFAULT 2
      CONSTRAINT root_path_unknown_code CHECK (root_path_unknown IN (1, 2, 3))
      CONSTRAINT root_path_known_or_reason CHECK ((root_path_unknown IS NULL) = (root_path IS NOT NULL));
    ALTER TABLE session ADD COLUMN root_signing_id TEXT;
    ALTER TABLE session ADD COLUMN root_signing_id_truncated INTEGER NOT NULL DEFAULT 0
      CONSTRAINT root_signing_id_truncated_flag CHECK (root_signing_id_truncated IN (0, 1))
      CONSTRAINT root_signing_id_truncated_with_id CHECK (root_signing_id IS NOT NULL OR root_signing_id_truncated = 0);
    ALTER TABLE session ADD COLUMN root_team_id TEXT;
    ALTER TABLE session ADD COLUMN root_team_id_truncated INTEGER NOT NULL DEFAULT 0
      CONSTRAINT root_team_id_truncated_flag CHECK (root_team_id_truncated IN (0, 1))
      CONSTRAINT root_team_id_truncated_with_id CHECK (root_team_id IS NOT NULL OR root_team_id_truncated = 0);
    ALTER TABLE session ADD COLUMN root_platform INTEGER
      CONSTRAINT root_platform_flag CHECK (root_platform IN (0, 1));
    ALTER TABLE session ADD COLUMN root_ad_hoc INTEGER
      CONSTRAINT root_ad_hoc_flag CHECK (root_ad_hoc IN (0, 1));
    ALTER TABLE session ADD COLUMN root_validity INTEGER
      CONSTRAINT root_validity_code CHECK (root_validity IN (0, 1, 2, 3))
      CONSTRAINT root_signing_whole CHECK ((root_platform IS NULL) = (root_signing_id IS NULL)
        AND (root_ad_hoc IS NULL) = (root_signing_id IS NULL) AND (root_validity IS NULL) = (root_signing_id IS NULL)
        AND (root_team_id IS NULL OR root_signing_id IS NOT NULL));
    ALTER TABLE session ADD COLUMN root_signing_unknown INTEGER DEFAULT 2
      CONSTRAINT root_signing_unknown_code CHECK (root_signing_unknown IN (1, 2, 3))
      CONSTRAINT root_signing_known_or_reason CHECK ((root_signing_unknown IS NULL) = (root_signing_id IS NOT NULL));
    """

    /// A session and the program its row has for it: what says whether where it connects may be stored.
    static let sessionRootProgram = """
    SELECT root_pid, root_start, agent_key, rule, root_path, root_path_truncated, root_path_unknown,
      root_signing_id, root_signing_id_truncated, root_team_id, root_team_id_truncated, root_platform, root_ad_hoc,
      root_validity, root_signing_unknown, root_signing_none
    FROM session WHERE id = :id
    """

    /// Writes the program a row has after it learned something of it. What it may learn is worked out from the row as
    /// it is, in the same transaction (`FlowRootProgram.taught(by:)`).
    static let sessionRootLearn = """
    UPDATE session SET root_path = :root_path, root_path_truncated = :root_path_truncated,
      root_path_unknown = :root_path_unknown, root_signing_id = :root_signing_id,
      root_signing_id_truncated = :root_signing_id_truncated, root_team_id = :root_team_id,
      root_team_id_truncated = :root_team_id_truncated, root_platform = :root_platform, root_ad_hoc = :root_ad_hoc,
      root_validity = :root_validity, root_signing_unknown = :root_signing_unknown,
      root_signing_none = :root_signing_none
    WHERE id = :id
    """

    /// Lets go of where the program of a session is (reason 3), once the session ended before the cut and nothing that
    /// is stored of it one by one or by the minute says where it connected: by its program such a session is found when
    /// its app joins the list of browsers. A connection first seen from the second cut on is still stored, so only the
    /// minutes before that are looked at.
    static let expiredSessionPaths = """
    UPDATE session SET root_path = NULL, root_path_truncated = 0, root_path_unknown = 3
    WHERE end_found_gone < :cut AND root_path IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM flow INDEXED BY flow_session_first_seen
        WHERE flow.session = session.id AND flow.destination IS NOT 1)
      AND id NOT IN (SELECT session FROM flow_minute INDEXED BY flow_minute_key
        WHERE minute < :connections_cut AND session IS NOT NULL AND destination IS NOT 1)
    """
}
