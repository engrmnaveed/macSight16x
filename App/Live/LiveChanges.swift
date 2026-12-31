// SPDX-License-Identifier: Apache-2.0

/// The changes of the lists of agents and browsers that are known, counted from one, and how far each has come
/// (docs/engineering/architecture.md §17.5).
///
/// Lists are as new as the latest change that was known when their reading began, and go by its number. A change that
/// is not in force stays owed, whatever became of the tries to make it.
struct LiveChanges<Lists: Sendable>: Sendable {
    /// Lists as new as the change of this number.
    struct Numbered: Sendable {
        let lists: Lists
        let number: Int
    }

    /// How many readings for a change may be under way. Where one does not come back another may, and with more of
    /// them each minute would add one.
    private static var readingsAtMost: Int {
        2
    }

    /// After how many tries that came to nothing the hold is one for long. There is one each minute, and the store can
    /// be busy for some minutes with a rebuild of its files, which is no fault.
    private static var triesUntilLong: Int {
        10
    }

    /// The number of the latest change that is known.
    private(set) var known = 0
    /// The latest one that a try was begun for, and the latest one that is in force.
    private var tried = 0
    private var inForce = 0
    /// How many tries have come to nothing since no change was owed.
    private var failed = 0

    /// The newest lists that came for a change and were not taken yet.
    private var arrived: Numbered?
    private(set) var readingsUnderWay = 0
    var defaultUnknown = false
    var unreadable = false

    /// Whether a change is known that is not in force. Nothing of what connects is stored until it is.
    var isOwed: Bool {
        !isInForce(known)
    }

    /// What is said of that to the person: nothing before a try has come to nothing, since most changes are in force a
    /// moment after they are known.
    var hold: LiveHold? {
        if defaultUnknown {
            return .defaultBrowserUnknown
        }
        guard isOwed, failed > 0 else { return nil }
        return failed < Self.triesUntilLong ? .forLists : .forListsSinceLong
    }

    func isInForce(_ number: Int) -> Bool {
        number <= inForce
    }

    /// Whether a try was begun with this change known. It may have come to nothing.
    func wasTried(_ number: Int) -> Bool {
        number <= max(tried, inForce)
    }

    /// One more change is known. Gives its number.
    mutating func oneMore() -> Int {
        known += 1
        return known
    }

    /// Lists as new as this change are in force. Where a later one is still owed the hold lasts, and its tries go on
    /// being counted: the pages must not be told in between that everything is stored.
    mutating func areInForce(upTo number: Int) {
        inForce = max(inForce, number)
        if !isOwed {
            failed = 0
        }
    }

    /// A try has come to nothing.
    mutating func tryFailed() {
        failed += 1
    }

    /// The changes that are owed are to be tried again.
    mutating func tryAgain() {
        tried = inForce
    }

    // MARK: - The readings

    /// Begins a try for every change that is known. Gives the number that a reading for it has, or `nil` where none is
    /// to be begun: lists that came late are as new, or as many readings as may be are under way.
    mutating func beginReading() -> Int? {
        tried = known
        guard arrived?.number != known, readingsUnderWay < Self.readingsAtMost else { return nil }
        readingsUnderWay += 1
        return known
    }

    /// A reading has come back, with lists or with none. Those of an older one do not take the place of newer ones.
    mutating func readingEnded(_ number: Int, with lists: Lists?) {
        readingsUnderWay -= 1
        guard let lists, number >= arrived?.number ?? 0 else { return }
        arrived = Numbered(lists: lists, number: number)
    }

    /// Takes the newest lists that came, if they are newer than those in force.
    mutating func takeLists() -> Numbered? {
        defer { arrived = nil }
        return arrived.flatMap { isInForce($0.number) ? nil : $0 }
    }
}
