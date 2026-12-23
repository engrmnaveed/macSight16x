// SPDX-License-Identifier: Apache-2.0

/// What is worked out again at a destination when a connection turns out to be another actor's, or is cleared.
///
/// A `+` before a column keeps SQLite from choosing an index on it. A busy actor's connections are many more than those
/// to one destination in a span, so these go through the index on the destination.
extension StoreSQL {
    // MARK: - Contacts

    static let contactExists = "SELECT 1 FROM contact WHERE actor = :actor AND destination = :destination"

    static let contactSeen = """
    INSERT INTO contact (actor, destination, first_seen, last_seen)
    VALUES (:actor, :destination, :first_seen, :last_seen)
    ON CONFLICT (actor, destination) DO UPDATE SET first_seen = min(first_seen, excluded.first_seen),
      last_seen = max(last_seen, excluded.last_seen)
    """

    /// After a connection was given to another actor, or cleared: works out again when the actor it was first given to
    /// contacted its destination, if that actor's first contact was this connection. It reads the actor's own rows to
    /// that destination.
    static let contactRecount = """
    UPDATE contact SET (first_seen, last_seen) = (SELECT ifnull(min(flow.first_seen), contact.first_seen),
      ifnull(max(flow.last_seen), contact.last_seen)
      FROM flow WHERE +flow.actor = contact.actor AND flow.destination = contact.destination
        AND flow.first_seen >= contact.first_seen)
    WHERE actor = :actor AND destination = :destination AND first_seen >= :first_seen
    """

    static let contactDeleteUnbacked = """
    DELETE FROM contact WHERE actor = :actor AND destination = :destination AND first_seen >= :first_seen
      AND NOT EXISTS (SELECT 1 FROM flow WHERE +flow.actor = contact.actor
        AND flow.destination = contact.destination AND flow.first_seen >= contact.first_seen)
    """

    /// The last sighting of a contact older than that connection, when it is no later than the connection's own: taken
    /// again from the actor's own rows. With no row left, the first sighting is the last thing known of it: retention
    /// keeps a row for 30 days, which is as long as it keeps a contact not seen again.
    static let contactForgetLast = """
    UPDATE contact SET last_seen = (SELECT ifnull(max(flow.last_seen), contact.first_seen) FROM flow
      WHERE +flow.actor = contact.actor AND flow.destination = contact.destination)
    WHERE actor = :actor AND destination = :destination AND first_seen < :first_seen AND last_seen <= :last_seen
    """

    // MARK: - First contact

    /// Whether an actor reached a destination before one of its connections there: its contact is older, or another of
    /// its connections was written first.
    static let placeReachedBefore = """
    SELECT EXISTS (SELECT 1 FROM contact WHERE contact.actor = :actor AND contact.destination = :destination
      AND (contact.first_seen < :first_seen OR EXISTS (SELECT 1 FROM flow
        WHERE +flow.actor = contact.actor AND flow.destination = contact.destination
          AND flow.first_seen >= contact.first_seen AND flow.id < :id)))
    """

    /// A connection's own answer for its actor, where it is known.
    static let flowFirstForActor = """
    UPDATE flow SET new_for_actor = :new_for_actor WHERE id = :id AND new_for_actor IS NOT NULL
    """

    /// The connection an actor's first contact was said of, when an earlier connection turns out to be the actor's.
    static let placeNoLongerFirst = """
    UPDATE flow SET new_for_actor = 0, rev = :rev WHERE id = (SELECT min(later.id) FROM flow AS later
      WHERE +later.actor = :actor AND later.destination = :destination AND later.first_seen >= :first_seen
        AND later.id > :id AND later.new_for_actor = 1 AND later.new_for_mac = 0)
    """

    /// The first of an actor's connections to a destination, when the actor's contact began with one of them.
    static let placeFirstForActor = """
    UPDATE flow SET new_for_actor = 1, rev = :rev
    WHERE id = (SELECT min(own.id) FROM flow AS own JOIN contact
        ON contact.actor = :actor AND contact.destination = :destination
        WHERE +own.actor = :actor AND own.destination = :destination AND own.first_seen >= contact.first_seen)
      AND new_for_actor = 0
      AND EXISTS (SELECT 1 FROM contact JOIN flow AS stored ON stored.destination = contact.destination
          AND stored.first_seen = contact.first_seen AND +stored.actor = contact.actor
        WHERE contact.actor = :actor AND contact.destination = :destination)
    """

    /// The first of all connections to a destination, when no contact there is older than what is stored.
    static let placeFirstForMac = """
    UPDATE flow SET new_for_actor = 1, new_for_mac = 1, rev = :rev
    WHERE id = (SELECT min(any_row.id) FROM flow AS any_row WHERE any_row.destination = :destination)
      AND new_for_mac = 0
      AND NOT EXISTS (SELECT 1 FROM contact WHERE contact.destination = :destination
        AND contact.first_seen < flow.first_seen
        AND NOT EXISTS (SELECT 1 FROM flow AS stored WHERE stored.destination = contact.destination
          AND stored.first_seen = contact.first_seen AND +stored.actor = contact.actor))
    """

    /// The other connection called its actor's first at a destination, where the first of all of them, which is this
    /// Mac's first, is that actor's too.
    static let placeOtherFirst = """
    UPDATE flow SET new_for_actor = 0, rev = :rev WHERE id = (SELECT min(later.id) FROM flow AS mac_first
      JOIN flow AS later ON later.destination = mac_first.destination AND +later.actor = mac_first.actor
      WHERE mac_first.id = (SELECT min(any_row.id) FROM flow AS any_row WHERE any_row.destination = :destination)
        AND mac_first.new_for_mac = 1 AND later.id > mac_first.id AND later.new_for_actor = 1
        AND later.new_for_mac = 0)
    """

    // MARK: - Destinations

    static let destinationDeleteUnnamed = """
    DELETE FROM destination WHERE id = :destination AND id <> 1
      AND NOT EXISTS (SELECT 1 FROM flow WHERE flow.destination = destination.id)
      AND NOT EXISTS (SELECT 1 FROM flow_minute WHERE flow_minute.destination = destination.id)
      AND NOT EXISTS (SELECT 1 FROM contact WHERE contact.destination = destination.id)
    """

    /// A destination others still name, with its times taken again from what is left, so that none of the cleared ones
    /// stays: from the contacts and the connections, or, where neither is left, from the minutes.
    static let destinationRecount = """
    UPDATE destination SET (first_seen, last_seen) = (
      SELECT ifnull(min(first_seen), (SELECT min(minute) FROM flow_minute WHERE destination = :destination)),
        ifnull(max(last_seen), (SELECT max(minute) FROM flow_minute WHERE destination = :destination))
      FROM (SELECT first_seen, last_seen FROM contact WHERE destination = :destination
        UNION ALL SELECT first_seen, last_seen FROM flow WHERE destination = :destination))
    WHERE id = :destination AND id <> 1
    """
}
