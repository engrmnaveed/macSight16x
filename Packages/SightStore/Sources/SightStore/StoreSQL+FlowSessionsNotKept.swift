// SPDX-License-Identifier: Apache-2.0

/// What takes a session back out of the store (store.md §15.7).
extension StoreSQL {
    /// The sessions started inside a session name it no more. Their chain may then be incomplete.
    static let sessionLeave = "UPDATE session SET outer = NULL, chain_complete = 0 WHERE outer = :id"

    static let sessionActor = "SELECT actor FROM session WHERE id = :id"

    /// When the first stored connection made in a session was first seen; NULL where there is none.
    static let sessionFirstConnection = "SELECT min(first_seen) FROM flow WHERE session = :id"

    /// Whether something names a session though none of its connections is stored one by one any more. The three tables
    /// have no index for it, so each is searched whole.
    static let sessionIsNamed = """
    SELECT EXISTS (SELECT 1 FROM process WHERE session = :id)
      OR EXISTS (SELECT 1 FROM flow_minute WHERE session = :id)
      OR EXISTS (SELECT 1 FROM flow_hour WHERE session = :id)
    """

    /// Leaves of a session what its first connection alone would have made: its key, its agent and its program. Where
    /// it worked, what started it and the session it was inside go, and so do its end and that its first sighting was
    /// its start. When its root process started stays: that is a part of the key, by which the connection names it.
    static let sessionAsConnected = """
    UPDATE session SET
      outer = NULL, chain_complete = 0,
      project_uuid = NULL, project_path = NULL, project_path_truncated = 0, project_none = 0, project_unknown = 2,
      host_name = NULL, host_none = 0, host_unknown = 2,
      first_seen = ifnull(:first_seen, first_seen), first_seen_is_start = 0,
      end_last_seen = NULL, end_found_gone = NULL, end_exact = NULL
    WHERE id = :id AND (outer IS NOT NULL OR project_unknown IS NOT 2 OR host_unknown IS NOT 2
      OR first_seen_is_start <> 0 OR first_seen < :first_seen OR end_found_gone IS NOT NULL)
    """

    static let sessionDelete = "DELETE FROM session WHERE id = :id"

    /// Deletes an actor that nothing names any more.
    static let actorDeleteUnnamed = """
    DELETE FROM actor WHERE id = :id
      AND NOT EXISTS (SELECT 1 FROM flow WHERE flow.actor = :id)
      AND NOT EXISTS (SELECT 1 FROM contact WHERE contact.actor = :id)
      AND NOT EXISTS (SELECT 1 FROM session WHERE session.actor = :id)
      AND NOT EXISTS (SELECT 1 FROM process WHERE process.actor = :id)
      AND NOT EXISTS (SELECT 1 FROM flow_minute WHERE flow_minute.actor = :id)
      AND NOT EXISTS (SELECT 1 FROM flow_hour WHERE flow_hour.actor = :id)
    """
}
