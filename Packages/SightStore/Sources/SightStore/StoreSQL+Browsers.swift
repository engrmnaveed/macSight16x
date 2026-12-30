// SPDX-License-Identifier: Apache-2.0

/// Finding what a browser's programs left under an actor that has other programs too, as macOS, and clearing it
/// (store.md §15.8).
///
/// A list is bound as one value, a JSON array that the statement takes apart. The connections meant are always those of
/// the processes found, outside any session, whose far end is still there in any part.
extension StoreSQL {
    // MARK: - Finding the programs

    /// Every program a stored process ran, by where it is and who signed it: some hundreds, however many processes.
    static let programs = """
    SELECT DISTINCT path, path_truncated, signing_id, signing_id_truncated, team_id, team_id_truncated, platform,
      ad_hoc, validity, signing_none
    FROM process WHERE path IS NOT NULL
    """

    /// The processes at some paths that have a connection with its far end.
    static let programProcesses = """
    SELECT id, path, path_truncated, signing_id, signing_id_truncated, team_id, team_id_truncated, platform, ad_hoc,
      validity, signing_none
    FROM process WHERE path IN (SELECT value FROM json_each(:paths))
      AND EXISTS (SELECT 1 FROM flow INDEXED BY flow_process
        WHERE flow.process = process.id AND flow.session IS NULL AND flow.destination IS NOT 1)
    ORDER BY id
    """

    /// Those of them that connected for one actor too, whether that connection has its far end or not.
    static let programProcessesOfActor = """
    SELECT id, path, path_truncated, signing_id, signing_id_truncated, team_id, team_id_truncated, platform, ad_hoc,
      validity, signing_none
    FROM process WHERE path IN (SELECT value FROM json_each(:paths))
      AND EXISTS (SELECT 1 FROM flow INDEXED BY flow_process
        WHERE flow.process = process.id AND flow.session IS NULL AND flow.destination IS NOT 1)
      AND EXISTS (SELECT 1 FROM flow INDEXED BY flow_process
        WHERE flow.process = process.id AND flow.session IS NULL AND flow.actor = :actor)
    ORDER BY id
    """

    /// The processes that one actor's connections with a far end are of, each once, whatever is known of its program.
    /// Where such a connection names no process, or one that is not there, there is a row with nothing in it.
    ///
    /// They are found by the actor, since a process may have made many connections for another one.
    static let actorProcesses = """
    SELECT process.id AS id, path, path_truncated, signing_id, signing_id_truncated, team_id, team_id_truncated,
      platform, ad_hoc, validity, signing_none
    FROM (SELECT DISTINCT process FROM flow INDEXED BY flow_actor_first_seen
      WHERE actor = :actor AND destination IS NOT 1) AS made LEFT JOIN process ON process.id = made.process
    """

    // MARK: - What the clearing meets

    /// Every connection to clear, of some actors or, where none is given, of whomever: who made it, where and when, and
    /// whether the roll-ups may still count it under the actor it had before (`scrubUnrolled`). A far end that was not
    /// known is at no place. They come in no order, since SQLite would hold them all in memory to sort them.
    static let programFound = """
    SELECT id, actor, destination, first_seen, new_for_mac,
      (join_flags & 16) = 16 AND rev > (SELECT ifnull(rolled_through_rev, 0) FROM flow_progress) AS unrolled
    FROM flow INDEXED BY flow_process
    WHERE process IN (SELECT value FROM json_each(:processes)) AND session IS NULL AND destination IS NOT 1
      AND (:actors IS NULL OR actor IN (SELECT value FROM json_each(:actors)))
    """

    /// Whether some actors have a contact at a place that is older than a time and than what is stored of it.
    static let programContactOlder = """
    SELECT EXISTS (SELECT 1 FROM contact WHERE contact.destination = :destination
      AND contact.actor IN (SELECT value FROM json_each(:actors)) AND contact.first_seen < :first_seen
      AND NOT EXISTS (SELECT 1 FROM flow AS stored WHERE stored.destination = contact.destination
        AND stored.first_seen = contact.first_seen AND +stored.actor = contact.actor))
    """

    // MARK: - Clearing

    /// The first of a process's connections after as many of them from a row on.
    static let programBound = """
    SELECT id FROM flow INDEXED BY flow_process WHERE process = :process AND id >= :from
    ORDER BY id LIMIT 1 OFFSET :count
    """

    /// What the scrub does to a listed actor's rows (`scrubFlows`), done to some of one process, for the actors that
    /// were given to `programFound`.
    static let programFlows = """
    UPDATE flow SET
      local_address = NULL, local_port = NULL, local_unknown = 3,
      remote_address = NULL, remote_port = NULL, remote_unknown = 3,
      host = NULL, host_truncated = 0, host_source = NULL, host_unknown = 3,
      new_for_actor = NULL, new_for_actor_unknown = 3, new_for_mac = NULL, new_for_mac_unknown = 3,
      destination = 1, destination_unknown = NULL, rev = numbered.revision
    FROM (SELECT id, :next + row_number() OVER (ORDER BY rev) - 1 AS revision FROM flow INDEXED BY flow_process
      WHERE process = :process AND id >= :from AND id < :to AND session IS NULL AND destination IS NOT 1
        AND (:actors IS NULL OR actor IN (SELECT value FROM json_each(:actors)))) AS numbered
    WHERE flow.id = numbered.id
    """

    /// Where and when each of an actor's stored connections went. SQLite would sort them all in memory to tell the
    /// first and the last at each place, so that is not asked of it.
    static let actorPlaces = """
    SELECT destination, first_seen, last_seen FROM flow INDEXED BY flow_actor_first_seen
    WHERE actor = :actor AND destination > 1
    """
    static let actorContacts = "SELECT destination, first_seen, last_seen FROM contact WHERE actor = :actor"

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

    /// How many rows an actor has in some minutes, and in some hours.
    static let actorMinuteRows = """
    SELECT count(*) FROM flow_minute WHERE minute IN (SELECT value FROM json_each(:starts)) AND actor = :actor
    """

    static let actorHourRows = """
    SELECT count(*) FROM flow_hour WHERE hour IN (SELECT value FROM json_each(:starts)) AND actor = :actor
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
