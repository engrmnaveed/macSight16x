// SPDX-License-Identifier: Apache-2.0

/// Finding what a browser's programs left under another actor, as macOS, and clearing it (store.md §15.8).
///
/// A list is bound as one value, a JSON array that the statement takes apart. The connections meant are always those of
/// the processes found, outside any session, whose far end is still there in any part.
extension StoreSQL {
    // MARK: - Finding the programs

    /// Every program a stored process ran, by where it is and who signed it: some hundreds, however many processes.
    static let programs = """
    SELECT DISTINCT path, path_truncated, signing_id, signing_id_truncated, team_id, team_id_truncated, platform,
      ad_hoc, validity
    FROM process WHERE path IS NOT NULL
    """

    /// The processes at some paths that have a connection with its far end.
    static let programProcesses = """
    SELECT id, path, path_truncated, signing_id, signing_id_truncated, team_id, team_id_truncated, platform, ad_hoc,
      validity
    FROM process WHERE path IN (SELECT value FROM json_each(:paths))
      AND EXISTS (SELECT 1 FROM flow INDEXED BY flow_process
        WHERE flow.process = process.id AND flow.session IS NULL AND flow.destination IS NOT 1)
    ORDER BY id
    """

    // MARK: - What the clearing meets

    /// Which actors connected where. A far end that was not known is at no place.
    static let programContacts = """
    SELECT DISTINCT actor, destination FROM flow INDEXED BY flow_process
    WHERE process IN (SELECT value FROM json_each(:processes)) AND session IS NULL AND destination IS NOT 1
    """

    /// Every place reached, and whether something else reached it first: the first connection made there is still
    /// stored and says that it was not new for this Mac, and no contact of its actors is older than what is stored. An
    /// older one may be the browser's own.
    static let programPlaces = """
    WITH reached AS MATERIALIZED (
      SELECT id, actor, destination, first_seen, new_for_mac FROM flow INDEXED BY flow_process
      WHERE process IN (SELECT value FROM json_each(:processes)) AND session IS NULL AND destination > 1)
    SELECT earliest.destination AS destination, earliest.new_for_mac IS 0
      AND NOT EXISTS (SELECT 1 FROM contact WHERE contact.destination = earliest.destination
        AND contact.actor IN (SELECT actor FROM reached) AND contact.first_seen < earliest.first_seen
        AND NOT EXISTS (SELECT 1 FROM flow AS stored WHERE stored.destination = contact.destination
          AND stored.first_seen = contact.first_seen AND +stored.actor = contact.actor)) AS others_before
    FROM (SELECT destination, min(id), first_seen, new_for_mac FROM reached GROUP BY destination) AS earliest
    """

    /// When each of an actor's connections was first seen.
    static let programFirstSeen = """
    SELECT DISTINCT first_seen FROM flow INDEXED BY flow_process
    WHERE process IN (SELECT value FROM json_each(:processes)) AND session IS NULL AND destination IS NOT 1
      AND actor = :actor
    """

    /// The same for those the roll-ups may still count under the actor they had before (`scrubUnrolled`).
    static let programUnrolled = """
    SELECT DISTINCT first_seen FROM flow INDEXED BY flow_process
    WHERE process IN (SELECT value FROM json_each(:processes)) AND session IS NULL AND destination IS NOT 1
      AND (join_flags & 16) = 16 AND rev > (SELECT ifnull(rolled_through_rev, 0) FROM flow_progress)
    """

    // MARK: - Clearing

    /// What the scrub does to a listed actor's rows (`scrubFlows`), done to these.
    static let programFlows = """
    UPDATE flow SET
      local_address = NULL, local_port = NULL, local_unknown = 3,
      remote_address = NULL, remote_port = NULL, remote_unknown = 3,
      host = NULL, host_truncated = 0, host_source = NULL, host_unknown = 3,
      new_for_actor = NULL, new_for_actor_unknown = 3, new_for_mac = NULL, new_for_mac_unknown = 3,
      destination = 1, destination_unknown = NULL, rev = numbered.revision
    FROM (SELECT id, :next + row_number() OVER (ORDER BY rev) - 1 AS revision FROM flow INDEXED BY flow_process
      WHERE process IN (SELECT value FROM json_each(:processes)) AND session IS NULL
        AND destination IS NOT 1) AS numbered
    WHERE flow.id = numbered.id
    """

    /// An actor's contacts that say something else than its stored connections, with what those say: nothing where none
    /// is left.
    static let contactsAstray = """
    SELECT contact.destination AS destination, stored.first_seen AS first_seen, stored.last_seen AS last_seen
    FROM contact LEFT JOIN (SELECT destination, min(first_seen) AS first_seen, max(last_seen) AS last_seen
        FROM flow INDEXED BY flow_actor_first_seen WHERE actor = :actor AND destination > 1
        GROUP BY destination) AS stored
      ON stored.destination = contact.destination
    WHERE contact.actor = :actor
      AND (stored.first_seen IS NOT contact.first_seen OR stored.last_seen IS NOT contact.last_seen)
    """

    static let contactDelete = "DELETE FROM contact WHERE actor = :actor AND destination = :destination"

    static let contactSet = """
    UPDATE contact SET first_seen = :first_seen, last_seen = :last_seen
    WHERE actor = :actor AND destination = :destination
    """

    // MARK: - The roll-ups of an actor

    /// The minutes in which an actor's rows count more connections than it still has, and name a place: one of those
    /// that are gone may have been the browser's.
    static let actorMinutesShort = """
    SELECT minute FROM (SELECT minute, sum(connections) AS counted FROM flow_minute WHERE actor = :actor
      GROUP BY minute HAVING max(destination IS NOT 1) = 1) AS made
    WHERE counted > (SELECT count(*) FROM flow INDEXED BY flow_actor_first_seen WHERE flow.actor = :actor
      AND flow.first_seen >= made.minute AND flow.first_seen < made.minute + 60)
    """

    static let actorHoursShort = """
    SELECT hour FROM (SELECT hour, sum(connections) AS counted FROM flow_hour WHERE actor = :actor
      GROUP BY hour HAVING max(class <> 3) = 1) AS made
    WHERE counted > (SELECT count(*) FROM flow INDEXED BY flow_actor_first_seen WHERE flow.actor = :actor
      AND flow.first_seen >= made.hour AND flow.first_seen < made.hour + 3600)
    """

    /// The places an actor's rows of some minutes name.
    static let actorMinutePlaces = """
    SELECT DISTINCT destination FROM flow_minute
    WHERE minute IN (SELECT value FROM json_each(:starts)) AND actor = :actor AND destination > 1
    """

    /// An actor's rows of some minutes added up as `scrubMinuteTotals` does it.
    static let actorMinuteTotals = """
    SELECT minute AS start, source, session, sum(connections) AS connections, sum(exact_starts) AS exact_starts,
      sum(ended) AS ended, sum(bytes_known) AS bytes_known, sum(bytes_unknown) AS bytes_unknown,
      sum(bytes_sent >> 32) AS sent_high, sum(bytes_sent & 4294967295) AS sent_low,
      sum(bytes_received >> 32) AS received_high, sum(bytes_received & 4294967295) AS received_low
    FROM flow_minute WHERE minute IN (SELECT value FROM json_each(:starts)) AND actor = :actor
    GROUP BY minute, source, session HAVING max(destination IS NOT 1) = 1
    """

    /// The same for its rows of some hours.
    static let actorHourTotals = """
    SELECT hour AS start, source, session, sum(connections) AS connections, sum(exact_starts) AS exact_starts,
      sum(ended) AS ended, sum(bytes_known) AS bytes_known, sum(bytes_unknown) AS bytes_unknown,
      sum(bytes_sent >> 32) AS sent_high, sum(bytes_sent & 4294967295) AS sent_low,
      sum(bytes_received >> 32) AS received_high, sum(bytes_received & 4294967295) AS received_low
    FROM flow_hour WHERE hour IN (SELECT value FROM json_each(:starts)) AND actor = :actor
    GROUP BY hour, source, session HAVING max(class <> 3) = 1
    """
}
