// SPDX-License-Identifier: Apache-2.0

import Foundation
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
/// in that session, or its root process is remembered and was in it. So one session always has one chain:
/// dropping the root's own entry does not lose the chain while a member still holds it, and a root that runs
/// other agents in its place and comes back finds the chain its session was first given. At most `capacity`
/// chains are kept only for their roots; past that, the chain of the session a root leaves is let go, and the
/// memory says it may have lost sessions.
///
/// It never claims what it could not have seen. It records when it `began`: a process that started no later than
/// that may have run another agent in its place before the memory saw it, so a chain built for a session it is
/// root of says it may be incomplete. And once it may have lost sessions, a process it first remembers in another
/// process's session may have been in one it dropped, so while the process stays there its chain says the same.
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

    /// When its owner began resolving processes as they appear. Emptying the memory does not change it.
    public let began: Date

    /// `began` in whole microseconds since 1970, rounded up, as process start times are kept.
    private let beganMicroseconds: Int64

    /// How many processes it dropped to make room since it was made. Above zero, answers for processes that
    /// were dropped may have lost their session or read `incomplete`.
    public private(set) var evictions = 0

    /// Whether it was ever emptied with `removeAll()`.
    public private(set) var wasEmptied = false

    /// Whether a session it once held may be gone: it has dropped a process, been emptied, or let go of a chain
    /// it kept for a root. A session that rested only on the memory, for a process handed to `launchd` or one
    /// that replaced its program, is then lost without a trace, so nothing it misses can be taken to mean "no
    /// session".
    public var mayHaveLostSessions: Bool {
        evictions > 0 || wasEmptied || rootChainsLetGo > 0
    }

    private var slots: [Slot] = []
    private var slotOf: [ProcessKey: Int]
    private var chainOf: [SessionRoot: HeldChain]
    private var oldest = Self.none
    private var newest = Self.none

    /// How many chains are kept only for their root process: no remembered process is in those sessions now.
    private var keptOnlyForRoot = 0

    /// How many chains it let go of while their root process was still remembered.
    private var rootChainsLetGo = 0

    private static let none = -1

    /// One remembered process, linked from the one used least recently to the one used most recently.
    private struct Slot {
        var key: ProcessKey
        var root: SessionRoot
        var older: Int
        var newer: Int
        /// The first of the sessions this process was root of whose chains are kept for it. The others follow
        /// through `HeldChain.nextOfRoot`.
        var rootOf: SessionRoot?
        /// Whether the memory may already have lost sessions when it first remembered the process: the process may
        /// have been in a session the memory dropped.
        var rememberedAfterLoss: Bool
    }

    /// A session's chain, how many remembered processes are in that session, and whether it is kept for its
    /// root process.
    private struct HeldChain {
        var chain: SessionChain
        var holders: Int
        var isKeptForRoot = false
        /// The next session the same root process was root of whose chain is kept for it.
        var nextOfRoot: SessionRoot?
    }

    /// Makes an empty memory whose owner began resolving processes as they appear at `began`. A capacity below
    /// one is raised to one.
    public init(capacity: Int = Self.defaultCapacity, began: Date) {
        self.capacity = max(1, capacity)
        self.began = began
        beganMicroseconds = Self.wholeMicroseconds(began)
        slotOf = Dictionary(minimumCapacity: self.capacity)
        // The sessions remembered processes are in, and as many again kept only for their roots.
        let chainLimit = self.capacity > Int.max / 2 ? self.capacity : self.capacity * 2
        chainOf = Dictionary(minimumCapacity: chainLimit)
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

    /// The chain of enclosing sessions kept for a session, while some remembered process is in it or its root
    /// process is remembered and was in it.
    public func chain(of session: SessionRoot) -> SessionChain? {
        chainOf[session]?.chain
    }

    /// Every session some remembered process is in, or a remembered root process was in, and its chain.
    public var chains: [SessionRoot: SessionChain] {
        chainOf.mapValues(\.chain)
    }

    /// Forgets a process, freeing its place, and the chains kept for it as a root. This is not counted as an
    /// eviction.
    public mutating func forget(_ key: ProcessKey) {
        guard let slot = slotOf.removeValue(forKey: key) else { return }
        releaseKeptForRoot(slot)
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
        keptOnlyForRoot = 0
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
    /// `chain` is kept for the session only if the memory holds none for it yet: a session keeps the chain it
    /// was first remembered with. When the process is the session's root, the chain is kept for it as long as
    /// the process is remembered, wherever it goes.
    mutating func remember(_ root: SessionRoot, chain: SessionChain, for key: ProcessKey) {
        if let slot = slotOf[key] {
            if slots[slot].root != root {
                let left = slots[slot].root
                hold(root, chain: chain, keptBy: root.process == key ? slot : nil)
                slots[slot].root = root
                release(left)
            }
            touch(slot)
            return
        }
        // Read before any drop this entry causes: only a loss before the process was first remembered counts.
        let afterLoss = mayHaveLostSessions
        let slot: Int
        if slots.count < capacity {
            slot = slots.count
            slots.append(Slot(key: key, root: root, older: Self.none, newer: Self.none, rememberedAfterLoss: afterLoss))
        } else {
            slot = oldest
            unlink(slot)
            slotOf[slots[slot].key] = nil
            releaseKeptForRoot(slot)
            release(slots[slot].root)
            slots[slot] = Slot(key: key, root: root, older: Self.none, newer: Self.none, rememberedAfterLoss: afterLoss)
            evictions += 1
        }
        hold(root, chain: chain, keptBy: root.process == key ? slot : nil)
        slotOf[key] = slot
        append(slot)
    }
}

extension AttributionMemory {
    /// Whether a process started no later than the memory began, so that it may have run another agent in its
    /// place before the memory saw it.
    func mayHaveMissedEarlierSessions(of process: ProcessKey) -> Bool {
        process.startMicroseconds <= beganMicroseconds
    }

    /// The chain of the session remembered for a process, as that process's answer gives it.
    ///
    /// A process is first remembered in another process's session only when it joined that session with nothing
    /// remembered for it. If the memory may already have lost sessions then, the process may have been in one it
    /// dropped, so while the process is in that session, the chain says it may be incomplete. A session the process
    /// is root of has a chain of its own.
    func chain(of session: SessionRoot, rememberedFor process: ProcessKey) -> SessionChain {
        var held = chain(of: session) ?? .notKnown
        // No entry is marked until the memory may have lost sessions, so until then the lookup is skipped.
        if session.process != process, mayHaveLostSessions, let slot = slotOf[process],
           slots[slot].rememberedAfterLoss
        {
            held.isComplete = false
        }
        return held
    }

    /// A moment in whole microseconds since 1970, rounded up. A moment that is not a number counts as the latest
    /// possible, so that no process is taken to have started after it; one out of range is pinned to the nearer
    /// end.
    private static func wholeMicroseconds(_ moment: Date) -> Int64 {
        let microseconds = (moment.timeIntervalSince1970 * 1_000_000).rounded(.up)
        if microseconds.isNaN || microseconds >= Double(Int64.max) {
            return Int64.max
        }
        if microseconds <= Double(Int64.min) {
            return Int64.min
        }
        return Int64(microseconds)
    }

    /// Counts one more remembered process in a session, keeping the chain it already has. When `rootSlot` is
    /// given, that slot holds the session's root process, and the chain is kept for it as long as the slot does.
    private mutating func hold(_ root: SessionRoot, chain: SessionChain, keptBy rootSlot: Int?) {
        // One lookup, and the entry changed in place, so that its chain is not copied.
        guard let index = chainOf.index(forKey: root) else {
            var held = HeldChain(chain: chain, holders: 1)
            if let rootSlot {
                held.isKeptForRoot = true
                held.nextOfRoot = slots[rootSlot].rootOf
                slots[rootSlot].rootOf = root
            }
            chainOf[root] = held
            return
        }
        if chainOf.values[index].holders == 0 {
            // It was kept only for its root.
            keptOnlyForRoot -= 1
        }
        chainOf.values[index].holders += 1
        if let rootSlot, !chainOf.values[index].isKeptForRoot {
            chainOf.values[index].isKeptForRoot = true
            chainOf.values[index].nextOfRoot = slots[rootSlot].rootOf
            slots[rootSlot].rootOf = root
        }
    }

    /// Counts one fewer remembered process in a session. Its chain stays while its root keeps it, within the
    /// chains kept only for roots; otherwise it is dropped.
    private mutating func release(_ root: SessionRoot) {
        guard let index = chainOf.index(forKey: root) else { return }
        chainOf.values[index].holders -= 1
        guard chainOf.values[index].holders == 0 else { return }
        if !chainOf.values[index].isKeptForRoot {
            chainOf.remove(at: index)
        } else if keptOnlyForRoot < capacity {
            keptOnlyForRoot += 1
        } else {
            // As many chains are kept only for their roots as the memory may hold: let this one go, and say so.
            let next = chainOf.values[index].nextOfRoot
            chainOf.remove(at: index)
            unlinkFromRoot(root, next: next)
            rootChainsLetGo += 1
        }
    }

    /// Stops keeping chains for the process in a slot that is being let go, and drops those no remembered
    /// process is in.
    private mutating func releaseKeptForRoot(_ slot: Int) {
        var current = slots[slot].rootOf
        slots[slot].rootOf = nil
        while let session = current, let index = chainOf.index(forKey: session) {
            current = chainOf.values[index].nextOfRoot
            if chainOf.values[index].holders == 0 {
                chainOf.remove(at: index)
                keptOnlyForRoot -= 1
            } else {
                chainOf.values[index].isKeptForRoot = false
                chainOf.values[index].nextOfRoot = nil
            }
        }
    }

    /// Takes a session out of the list of chains kept for its root process, whose next entry is `next`.
    private mutating func unlinkFromRoot(_ root: SessionRoot, next: SessionRoot?) {
        guard let owner = slotOf[root.process] else { return }
        if slots[owner].rootOf == root {
            slots[owner].rootOf = next
            return
        }
        var current = slots[owner].rootOf
        while let session = current {
            let following = chainOf[session]?.nextOfRoot
            if following == root {
                chainOf[session]?.nextOfRoot = next
                return
            }
            current = following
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
