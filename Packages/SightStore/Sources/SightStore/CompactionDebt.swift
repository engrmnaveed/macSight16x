// SPDX-License-Identifier: Apache-2.0

/// Why the database's files are to be rebuilt without what was deleted, which says how long that may wait (store.md
/// §15.8). The number is the mark in the file.
enum CompactionReason: Int {
    /// Something was cleared that a person erased or took back, or that Sight may not keep. The next start does not go
    /// on without it.
    case cleared = 1

    /// Rows went by their age, as every day. Neither a start nor a quit waits for it.
    case aged = 2

    /// What a mark says, or `nil` where nothing is owed. A number that this version does not know is taken for the one
    /// that may not wait.
    init?(mark: Int) {
        guard mark != 0 else { return nil }
        self = Self(rawValue: mark) ?? .cleared
    }
}

/// The compaction that is owed, and how much of it is done.
struct CompactionDebt {
    /// Why one is owed, or `nil`.
    private(set) var reason: CompactionReason?

    /// How often one was asked for. A rebuild pays for what had asked before it began, and for nothing since.
    private(set) var asked = 0

    /// How often one had been asked for when the last rebuild began that was finished.
    private var rebuilt: Int?

    /// How often one had been asked for when the last rebuild began whose log was emptied too.
    private var cleaned: Int?

    /// What `SightDatabase.othersVersion(_:)` was before the last rebuild began that was finished.
    private(set) var version: Int?

    /// Whether the file was rebuilt since anything asked last, so that only its log is still to be emptied.
    var isRebuilt: Bool {
        rebuilt == asked
    }

    /// Whether the last rebuild would pay by what this store knows, but others have changed the file since, by what
    /// their version is now.
    func isOvertaken(at version: Int?) -> Bool {
        isRebuilt && self.version != version
    }

    /// Whether the files keep nothing any more of what one was asked for, by what `asked` was after that.
    func isPaid(for number: Int) -> Bool {
        cleaned.map { $0 >= number } ?? false
    }

    init(_ reason: CompactionReason? = nil) {
        self.reason = reason
    }

    /// Something was deleted. What may not wait is not put off by what may.
    mutating func owe(_ reason: CompactionReason) {
        asked += 1
        if self.reason != .cleared {
            self.reason = reason
        }
    }

    /// The file was rebuilt, for everything that had asked by then: nothing is written while it is. `version` is the
    /// others', read before it began.
    mutating func wasRebuilt(at version: Int?) {
        rebuilt = asked
        self.version = version
    }

    /// The log was emptied, so the files are as the last rebuild left them. More may have asked in between.
    mutating func logWasEmptied() {
        cleaned = rebuilt
    }

    /// The file was rebuilt and its log emptied, and nothing asked in between here. What the file's mark says then is
    /// left of others.
    mutating func paid(but left: CompactionReason?) {
        reason = nil
        if let left {
            owe(left)
        }
    }
}
