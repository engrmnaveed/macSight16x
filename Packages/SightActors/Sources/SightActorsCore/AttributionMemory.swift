// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Which session each process was found in, kept so that a session outlasts the links that showed it.
///
/// Only session answers are kept: a process remembered in a session stays in it after its parent exits or
/// it is handed to `launchd`. The memory is bounded. When it is full, the process used least recently is
/// dropped and counted in `evictions`. Its storage is set aside when it is made and does not grow. Its
/// owner forgets a process once nothing will ask about it again, and empties the memory when the registry
/// changes.
///
/// It also keeps one chain of enclosing sessions for each session, for as long as any remembered process is
/// in that session. So one session always has one chain, and dropping the root's own entry does not lose
/// the chain while a member still holds it.
///
/// The capacity is the owner's choice. A process still running can be dropped, and then read `incomplete`
/// or lose its session, unless the owner forgets each process once nothing will ask about it again and the
/// capacity covers every process that can still be asked about: the running ones, and the exited ones whose
/// records the table still keeps. Otherwise software that starts many processes can push a chosen one out.
public struct AttributionMemory: Sendable {
    /// How many processes a memory holds unless told otherwise.
    public static let defaultCapacity = 2048

    /// The most processes it holds.
    public let capacity: Int

    /// How many processes it dropped to make room since it was made. Above zero, answers for processes that
    /// were dropped may have lost their session or read `incomplete`.
    public private(set) var evictions = 0

    /// Whether it was ever emptied with `removeAll()`.
    public private(set) var wasEmptied = false

    /// Whether a session it once held may be gone: it has dropped a process or been emptied. A session that
    /// rested only on the memory, for a process handed to `launchd` or one that replaced its program, is then
    /// lost without a trace, so nothing it misses can be taken to mean "no session".
    public var mayHaveLostSessions: Bool {
        evictions > 0 || wasEmptied
    }

    private var slots: [Slot] = []
    private var slotOf: [ProcessKey: Int]
    private var chainOf: [SessionRoot: HeldChain]
    private var oldest = Self.none
    private var newest = Self.none

    private static let none = -1

    /// One remembered process, linked from the one used least recently to the one used most recently.
    private struct Slot {
        var key: ProcessKey
        var root: SessionRoot
        var older: Int
        var newer: Int
    }

    /// A session's chain and how many remembered processes are in that session.
    private struct HeldChain {
        var chain: SessionChain
        var holders: Int
    }

    /// Makes an empty memory. A capacity below one is raised to one.
    public init(capacity: Int = Self.defaultCapacity) {
        self.capacity = max(1, capacity)
        slotOf = Dictionary(minimumCapacity: self.capacity)
        chainOf = Dictionary(minimumCapacity: self.capacity)
        slots.reserveCapacity(self.capacity)
    }

    /// How many processes it holds.
    public var count: Int {
        slotOf.count
    }

    /// Whether it holds no process.
    public var isEmpty: Bool {
        slotOf.isEmpty
    }

    /// The session remembered for a process, without counting it as a use.
    public func session(of key: ProcessKey) -> SessionRoot? {
        slotOf[key].map { slots[$0].root }
    }

    /// Every remembered process and its session.
    public var entries: [ProcessKey: SessionRoot] {
        slotOf.mapValues { slots[$0].root }
    }

    /// The chain of enclosing sessions kept for a session, while some remembered process is in it.
    public func chain(of session: SessionRoot) -> SessionChain? {
        chainOf[session]?.chain
    }

    /// Every session some remembered process is in, and its chain.
    public var chains: [SessionRoot: SessionChain] {
        chainOf.mapValues(\.chain)
    }

    /// Forgets a process, freeing its place. This is not counted as an eviction.
    public mutating func forget(_ key: ProcessKey) {
        guard let slot = slotOf.removeValue(forKey: key) else { return }
        release(slots[slot].root)
        unlink(slot)
        // Move the last slot into the freed place, so the used slots stay at the front.
        let last = slots.count - 1
        if slot != last {
            slots[slot] = slots[last]
            slotOf[slots[slot].key] = slot
            relink(from: last, to: slot)
        }
        slots.removeLast()
    }

    /// Forgets every process. The capacity and the count of evictions stay.
    public mutating func removeAll() {
        slots.removeAll(keepingCapacity: true)
        slotOf.removeAll(keepingCapacity: true)
        chainOf.removeAll(keepingCapacity: true)
        wasEmptied = true
        oldest = Self.none
        newest = Self.none
    }

    /// The session remembered for a process, counting it as a use.
    mutating func recall(_ key: ProcessKey) -> SessionRoot? {
        guard let slot = slotOf[key] else { return nil }
        touch(slot)
        return slots[slot].root
    }

    /// Remembers a process's session, dropping the process used least recently if the memory is full.
    ///
    /// `chain` is kept for the session only if no remembered process is in it yet: a session keeps the chain
    /// it was first remembered with.
    mutating func remember(_ root: SessionRoot, chain: SessionChain, for key: ProcessKey) {
        if let slot = slotOf[key] {
            if slots[slot].root != root {
                release(slots[slot].root)
                hold(root, chain: chain)
                slots[slot].root = root
            }
            touch(slot)
            return
        }
        let slot: Int
        if slots.count < capacity {
            slot = slots.count
            slots.append(Slot(key: key, root: root, older: Self.none, newer: Self.none))
        } else {
            slot = oldest
            unlink(slot)
            slotOf[slots[slot].key] = nil
            release(slots[slot].root)
            slots[slot] = Slot(key: key, root: root, older: Self.none, newer: Self.none)
            evictions += 1
        }
        hold(root, chain: chain)
        slotOf[key] = slot
        append(slot)
    }

    /// Counts one more remembered process in a session, keeping the chain it already has.
    private mutating func hold(_ root: SessionRoot, chain: SessionChain) {
        if chainOf[root] != nil {
            chainOf[root]?.holders += 1
        } else {
            chainOf[root] = HeldChain(chain: chain, holders: 1)
        }
    }

    /// Counts one fewer remembered process in a session, and drops its chain when none is left.
    private mutating func release(_ root: SessionRoot) {
        guard let held = chainOf[root] else { return }
        if held.holders > 1 {
            chainOf[root]?.holders -= 1
        } else {
            chainOf[root] = nil
        }
    }

    private mutating func touch(_ slot: Int) {
        guard slot != newest else { return }
        unlink(slot)
        append(slot)
    }

    private mutating func append(_ slot: Int) {
        slots[slot].older = newest
        slots[slot].newer = Self.none
        if newest != Self.none {
            slots[newest].newer = slot
        } else {
            oldest = slot
        }
        newest = slot
    }

    private mutating func unlink(_ slot: Int) {
        let older = slots[slot].older
        let newer = slots[slot].newer
        if older != Self.none {
            slots[older].newer = newer
        } else {
            oldest = newer
        }
        if newer != Self.none {
            slots[newer].older = older
        } else {
            newest = older
        }
        slots[slot].older = Self.none
        slots[slot].newer = Self.none
    }

    /// Points the neighbours of a slot that moved from `old` to `new` at its new place.
    private mutating func relink(from old: Int, to new: Int) {
        let older = slots[new].older
        let newer = slots[new].newer
        if older != Self.none {
            slots[older].newer = new
        } else if oldest == old {
            oldest = new
        }
        if newer != Self.none {
            slots[newer].older = new
        } else if newest == old {
            newest = new
        }
    }
}
