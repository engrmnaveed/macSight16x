// SPDX-License-Identifier: Apache-2.0

/// The apps that are on the list of browsers by the person's hand, and every statement that names them (store.md §19).
/// Only `PersonsBrowserStore` runs what is here: no erase, retention or scrub of another's rows may take one, since
/// Sight would then store where that app connects.
extension StoreSQL {
    /// Migration `browsers-1`: the apps the person added to the list of browsers, and those Sight saw as their default
    /// browser. Released migrations never change; a change is a new one.
    ///
    /// A number is never given a second time (`AUTOINCREMENT`): whoever still holds that of an app which was taken off
    /// could else take another one off by it. `place` is where the app's bundle is, an absolute path with no slash at
    /// its end. The team, the identifier and the file name of the app's own program are there together or not at all:
    /// they are what a checked signature gave. Each app at each place is one row: two copies of one app are two, and a
    /// place has one app with no signature at the most. `name` is what the app calls itself. `ground` is 0 for one the
    /// person added and 1 for one that was seen as the default browser. `since` is Unix seconds by the Mac's clock.
    /// `GLOB` reads a text up to its first NUL, so each CHECK that uses it refuses one.
    ///
    /// `own_browsers_used` has one row once Sight's own list was used: the number of the last one.
    static let browsers1 = """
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
    CREATE UNIQUE INDEX persons_browser_signed ON persons_browser (place, team_id, signing_id);
    CREATE UNIQUE INDEX persons_browser_unsigned ON persons_browser (place) WHERE team_id IS NULL;
    CREATE TABLE own_browsers_used (
      id INTEGER PRIMARY KEY CONSTRAINT own_browsers_one CHECK (id = 1),
      sequence INTEGER NOT NULL CONSTRAINT own_browsers_sequence CHECK (sequence >= 1)
    ) STRICT;
    """

    /// Every app, in the order they came to the list.
    static let personsBrowsers = """
    SELECT id, place, team_id, signing_id, program, name, ground, since FROM persons_browser ORDER BY id
    """

    /// Those that were found at one place. Text is compared by its bytes.
    static let personsBrowsersAt = """
    SELECT id, place, team_id, signing_id, program, name, ground, since FROM persons_browser
    WHERE place = :place ORDER BY id
    """

    /// How many apps the person added.
    static let personsBrowsersAdded = "SELECT count(*) AS added FROM persons_browser WHERE ground = 0"

    static let personsBrowserKeep = """
    INSERT INTO persons_browser (place, team_id, signing_id, program, name, ground, since)
    VALUES (:place, :team_id, :signing_id, :program, :name, :ground, :since)
    """

    /// What an app that is there is like now. Where it is, why it is on the list and since when stay.
    static let personsBrowserUpdate = """
    UPDATE persons_browser SET team_id = :team_id, signing_id = :signing_id, program = :program, name = :name
    WHERE id = :id AND place = :place
    """

    static let personsBrowserTakeOff = "DELETE FROM persons_browser WHERE id = :id"

    // MARK: - The number of Sight's own list

    static let ownBrowsersUsed = "SELECT sequence FROM own_browsers_used"
    static let ownBrowsersNote = """
    INSERT INTO own_browsers_used (id, sequence) VALUES (1, :sequence)
    ON CONFLICT (id) DO UPDATE SET sequence = excluded.sequence
    """
}
