// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Which session each process was found in, kept so that a session outlasts the links that showed it.
///
/// Only session answers are kept: a process remembered in a session stays in it after its parent exits or
/// it is handed to `launchd`. The memory is bounded. When it is full, the process used least recently is
/// dropped and counted in `evictions`. Its storage is set aside when it is made and does not grow, unless its
/// owner asks it to set storage aside as it fills (`Reservation`). Its owner forgets a process once nothing will
/// ask about it again, tells it when a session ends (`markEnded(_:)`), and tells it when the registry changes
/// (`noteRegistryChange()`), which forgets nothing. It cannot be emptied: an owner that must start again makes a new
/// memory, with `began` set to when it starts again, so that what the new memory never saw reads as possibly
/// incomplete.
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

    /// When it sets its storage aside.
    public let reservation: Reservation

    /// When its owner began resolving processes as they appear.
    public let began: Date

    /// `began` in whole microseconds since 1970, rounded up, as process start times are kept.
    private let beganMicroseconds: Int64

    /// How many processes it dropped to make room since it was made. Above zero, answers for processes that
    /// were dropped may have lost their session or read `incomplete`.
    public private(set) var evictions = 0

    /// How many times its owner said the registry changed (`noteRegistryChange()`).
    public private(set) var registryChanges = 0

    /// The time the latest change of registry file is compared with, or `nil` if its owner never said the registry
    /// changed: the latest start, in whole microseconds as process keys keep it, of any process a walk had read with
    /// the memory by then, or `Int64.min` if none had. A file used before was applied only to processes a walk read,
    /// so it can have missed a session only above a process that started no later than this.
    public private(set) var latestStartBeforeChange: Int64?

    /// The latest start of any process a walk has read with the memory, or `Int64.min` before the first.
    private(set) var latestStartRead = Int64.min

    /// Whether a session it once held, or should have held, may be gone above some process: it has dropped a process
    /// or let go of a chain it kept for a root, or the registry changed. A session that rested only on the memory, for
    /// a process handed to `launchd` or one that replaced its program, is then lost without a trace; and a registry
    /// file used before may have missed a session the new one would have seen. So nothing it misses can be taken to
    /// mean "no session". After a change of file alone, an answer whose walk shows that everything above it started
    /// later than `latestStartBeforeChange` is not in that doubt (`mayHaveLostSessions(above:)`).
    public var mayHaveLostSessions: Bool {
        evictions > 0 || rootChainsLetGo > 0 || registryChanges > 0
    }

    // The storage below is internal only so that the memory's extensions in other files reach it.

    var slots: [Slot] = []
    var slotOf: [ProcessKey: Int]
    var chainOf: [SessionRoot: HeldChain]
    var oldest = Self.none
    var newest = Self.none

    /// How many chains are kept only for their root process: no remembered process is in those sessions now.
    private var keptOnlyForRoot = 0

    /// How many chains it let go of while their root process was still remembered.
    private var rootChainsLetGo = 0

    static let none = -1

    /// One remembered process, linked from the one used least recently to the one used most recently.
    struct Slot {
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
    struct HeldChain {
        var chain: SessionChain
        var holders: Int
        var isKeptForRoot = false
        /// The next session the same root process was root of whose chain is kept for it.
        var nextOfRoot: SessionRoot?
        /// Whether the owner marked the session ended.
        var hasEnded = false
    }

    /// Makes an empty memory whose owner began resolving processes as they appear at `began`. A capacity below
    /// one is raised to one. Its storage is set aside when it is made unless `reserving` says as it fills.
    public init(capacity: Int = Self.defaultCapacity, began: Date, reserving: Reservation = .whenMade) {
        self.capacity = max(1, capacity)
        self.began = began
        reservation = reserving
        beganMicroseconds = Self.wholeMicroseconds(began)
        guard reserving == .whenMade else {
            slotOf = [:]
            chainOf = [:]
            return
        }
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

    /// Marks a session ended, as its owner's end rule says. From then on a process that would join it by running its
    /// agent, or stay in it while it runs the agent in place of something else, starts a session of its own inside it
    /// (actors-and-agents §2 step 3); its root stays in it. The mark lasts as long as the memory keeps the session's
    /// chain, so a session it keeps no chain for is not marked.
    public mutating func markEnded(_ session: SessionRoot) {
        guard let index = chainOf.index(forKey: session) else { return }
        chainOf.values[index].hasEnded = true
    }

    /// Whether its owner marked this session ended, while the memory keeps the session's chain.
    public func hasEnded(_ session: SessionRoot) -> Bool {
        chainOf[session]?.hasEnded ?? false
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

    /// Notes that its owner's recognizer now reads another registry file. It forgets nothing: a process remembered in a
    /// session keeps it, and a session marked ended stays marked. Every chain it holds says it may be incomplete, for
    /// good. From now on it may have lost sessions above a process the file used before was applied to, since that file
    /// may have missed a session the new one would have seen: a chain built afresh, and a join of a process it
    /// remembers nothing for, says it may be incomplete too, unless the walk reached `launchd` or a remembered process
    /// and every process it reached started later than the latest start a walk had read by now
    /// (`latestStartBeforeChange`).
    public mutating func noteRegistryChange() {
        registryChanges += 1
        // A running maximum, so a change never lowers the time an earlier one set.
        latestStartBeforeChange = max(latestStartBeforeChange ?? .min, latestStartRead)
        var index = chainOf.startIndex
        while index != chainOf.endIndex {
            chainOf.values[index].chain.isComplete = false
            chainOf.formIndex(after: &index)
        }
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
    /// the process is remembered, wherever it goes. `reach` is what the walk that found the session shows above the
    /// process (`mayHaveLostSessions(above:)`); `nil`, the default, shows nothing.
    mutating func remember(_ root: SessionRoot, chain: SessionChain, for key: ProcessKey, above reach: Int64? = nil) {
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
        let afterLoss = mayHaveLostSessions(above: reach)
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

    /// Whether a process may have been in a session the memory lost, or that a registry file used before missed, given
    /// what the walk its answer rests on shows above it: `reach` is the earliest start among every process the walk
    /// reached, the parent it stopped at included, when the walk reached `launchd` or a remembered process, and `nil`
    /// when it stopped anywhere else and so could not compare what lies above (`Walk.reach`).
    ///
    /// A drop or a chain let go may have lost a session anywhere, so it always counts. A change of file counts unless
    /// the walk shows that everything above started later than the latest start a walk had read before the change.
    /// Equal is no later, and a walk that shows nothing keeps the doubt.
    func mayHaveLostSessions(above reach: Int64?) -> Bool {
        if evictions > 0 || rootChainsLetGo > 0 {
            return true
        }
        guard let changedAfter = latestStartBeforeChange else { return false }
        guard let reach else { return true }
        return reach <= changedAfter
    }

    /// Notes the latest start among the processes a walk read, the ones a registry file was applied to.
    mutating func noteRead(_ walk: Walk) {
        latestStartRead = max(latestStartRead, walk.latest)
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
}
