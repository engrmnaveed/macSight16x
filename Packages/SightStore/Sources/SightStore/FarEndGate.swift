// SPDX-License-Identifier: Apache-2.0

import SightFlows

/// Whether what is stored of where things connected may be read (store.md §15.8).
///
/// It is closed for as long as the file may hold where a listed browser connected: from the moment a list is named, or
/// the daily search finds something, until the clearing has succeeded, and from every start on, when no list is known.
/// A read asks before it begins and again at its end. One that was under way when the gate closed gives nothing, though
/// the gate may be open again by then: what it read is from before the clearing.
struct FarEndGate {
    /// What the file is cleared by.
    enum Clearing: CaseIterable {
        /// The list that was named last: every connection of what it holds.
        case list
        /// What the daily search found: a listed browser's programs that connected for another actor, or agents'
        /// sessions that are a browser's by their program.
        case programs
    }

    /// One closing. Only the last of its kind opens the gate again.
    struct Turn: Equatable {
        fileprivate let clearing: Clearing
        fileprivate let number: Int

        var isList: Bool {
            clearing == .list
        }
    }

    /// What holds the gate closed, and how each stands.
    private var closed: [Clearing: (turn: Turn, state: FlowClearing)] = [
        .list: (Turn(clearing: .list, number: 0), .underWay),
    ]

    /// How often it was closed.
    private var closings = 0

    var memory = FlowMemory()
    private(set) var hasCleared = false
    private(set) var hold: FlowHold?
    private(set) var attempts = 0

    /// Start a new writer closed, even when reusing the same database. A pending hold survives it.
    mutating func start() {
        memory = FlowMemory()
        hasCleared = false
        _ = close(for: .list)
    }

    mutating func holdWriting() -> FlowHold {
        closings += 1
        let next = FlowHold()
        hold = next
        return next
    }

    mutating func failedAttempt(_ change: FlowHold) -> Bool {
        guard hold === change else { return false }
        attempts += 1
        return attempts == 10
    }

    mutating func resume(_ proof: FlowClearance) -> Bool {
        guard hold === proof.hold, !isListOwed, memory.browsers == proof.browsers else { return false }
        hold = nil
        attempts = 0
        hasCleared = true
        return true
    }

    /// Why nothing may be read, or `nil` when it may.
    var clearing: FlowClearing? {
        (closed[.list] ?? closed[.programs])?.state ?? (hold == nil ? nil : .underWay)
    }

    /// Whether the list that was named last is still to be cleared by.
    var isListOwed: Bool {
        closed[.list] != nil
    }

    // MARK: - Clearing

    /// Closes it for a clearing that is about to begin.
    mutating func close(for clearing: Clearing) -> Turn {
        closings += 1
        let turn = Turn(clearing: clearing, number: closings)
        closed[clearing] = (turn, .underWay)
        return turn
    }

    /// Lets the clearing that is still owed be done once more, though another try may be under way, and gives its
    /// closing: whichever is through first opens the gate, and none closes it anew. `nil` where nothing is owed.
    mutating func tryAgain() -> Turn? {
        let clearing: Clearing = isListOwed ? .list : .programs
        closed[clearing]?.state = .underWay
        return closed[clearing]?.turn
    }

    /// Says that a clearing failed. The gate stays closed.
    mutating func failed(_ turn: Turn, _ failure: FlowClearingFailure) {
        guard closed[turn.clearing]?.turn == turn else { return }
        closed[turn.clearing]?.state = .failed(failure)
    }

    /// Says that a clearing is done. One by the list clears what the daily search looks for as well.
    mutating func cleared(_ turn: Turn) {
        guard closed[turn.clearing]?.turn == turn else { return }
        closed[turn.clearing] = nil
        if turn.clearing == .list {
            hasCleared = true
            closed[.programs] = nil
        }
    }

    /// The closing for a clearing that is still owed, or `nil`. Two searches for the same can be under way, so one that
    /// finds nothing opens what was closed when it began, and nothing that another has closed since.
    func turn(of clearing: Clearing) -> Turn? {
        closed[clearing]?.turn
    }

    /// Says that nothing is stored any more that the daily search looks for.
    mutating func foundNoPrograms() {
        closed[.programs] = nil
    }

    // MARK: - Reading

    mutating func erased() {
        closings += 1
        memory.history = ContactHistory()
        memory.farEndsLeftOut = 0
        foundNoPrograms()
    }

    /// Lets a read begin. The answer is to be given back at its end.
    func begin() throws(FlowReadError) -> Int {
        if let clearing {
            throw .clearing(clearing)
        }
        return closings
    }

    /// Lets a read that began give what it read: only where the gate has not been closed since.
    func end(_ begun: Int) throws(FlowReadError) {
        guard try begin() == begun else { throw .clearing(.underWay) }
    }
}
