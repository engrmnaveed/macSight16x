// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightVitals
import Synchronization

/// A process list the test writes. The person's own processes answer from a script, one answer per call with the
/// last repeated; other accounts' processes are only listed. It counts the calls, so tests can see what a pass asks.
final class ScriptedProcessSystem: ProcessSystem {
    /// The user the scripted processes belong to.
    static let user: uid_t = 501

    struct Script {
        var identities: [ProcessLookup<ProcessIdentity>]
        var usages: [ProcessLookup<ProcessResourceUsage>]
        var path: ProcessLookup<String>
    }

    struct Calls: Equatable {
        var identity = 0
        var usage = 0
        var path = 0
    }

    private struct State {
        var own: [Int32]? = []
        var others: [Int32] = []
        var scripts: [Int32: Script] = [:]
        var calls: [Int32: Calls] = [:]
        var ticks: [CPUTicks]?
        var time = ProcessFixtures.time(0)
        /// Lists of every pid to give, one per call, before the usual one.
        var allLists: [[Int32]] = []
    }

    private let state = Mutex(State())

    static func identity(_ pid: Int32, start: Int64 = ProcessFixtures.start, name: String = "tool") -> ProcessIdentity {
        ProcessIdentity(key: ProcessFixtures.key(pid, start: start), name: .known(name), isZombie: false)
    }

    static func usage(
        cpu: UInt64 = 1,
        footprint: UInt64 = 1,
        started: UInt64 = 1,
        hasExited: Bool = false,
        executable: UInt8 = 1
    ) -> ProcessResourceUsage {
        ProcessResourceUsage(
            cpuTime: cpu,
            footprint: footprint,
            diskRead: 0,
            diskWritten: 0,
            energy: 0,
            started: started,
            hasExited: hasExited,
            executable: UUID(uuid: (executable, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        )
    }

    /// Makes the person's own list unreadable (`nil`) or sets its order.
    func listOwn(_ pids: [Int32]?) {
        state.withLock { $0.own = pids }
    }

    /// Lists a process of another account, which is never asked anything.
    func addOther(_ pid: Int32) {
        state.withLock { $0.others.append(pid) }
    }

    /// Adds one of the person's own processes that answers as scripted, or replaces its script, and lists it.
    func add(
        _ pid: Int32,
        identities: [ProcessLookup<ProcessIdentity>]? = nil,
        usages: [ProcessLookup<ProcessResourceUsage>] = [.found(usage())],
        path: ProcessLookup<String> = .found(ProcessFixtures.Paths.tool)
    ) {
        state.withLock { state in
            state.scripts[pid] = Script(
                identities: identities ?? [.found(Self.identity(pid))],
                usages: usages,
                path: path
            )
            state.calls[pid] = Calls()
            if state.own?.contains(pid) == false {
                state.own?.append(pid)
            }
        }
    }

    func setTicks(_ ticks: [CPUTicks]?) {
        state.withLock { $0.ticks = ticks }
    }

    func calls(to pid: Int32) -> Calls {
        state.withLock { $0.calls[pid] ?? Calls() }
    }

    func processIDs() -> [Int32]? {
        state.withLock { state in
            guard state.allLists.isEmpty else { return state.allLists.removeFirst() }
            return state.own.map { $0 + state.others }
        }
    }

    /// Gives these lists of every pid, one per call, before going back to the own and other processes.
    func giveAllLists(_ lists: [[Int32]]) {
        state.withLock { $0.allLists = lists }
    }

    func setTime(_ seconds: Double) {
        state.withLock { $0.time = ProcessFixtures.time(seconds) }
    }

    func now() -> ProcessPassTime {
        state.withLock { $0.time }
    }

    func processIDs(ofUser user: uid_t) -> [Int32]? {
        state.withLock { user == Self.user ? $0.own : [] }
    }

    func identity(of pid: Int32) -> ProcessLookup<ProcessIdentity> {
        state.withLock { state in
            let call = state.calls[pid, default: Calls()].identity
            state.calls[pid, default: Calls()].identity += 1
            guard let script = state.scripts[pid] else { return .refused }
            return script.identities[min(call, script.identities.count - 1)]
        }
    }

    func usage(of pid: Int32) -> ProcessLookup<ProcessResourceUsage> {
        state.withLock { state in
            let call = state.calls[pid, default: Calls()].usage
            state.calls[pid, default: Calls()].usage += 1
            guard let script = state.scripts[pid] else { return .refused }
            return script.usages[min(call, script.usages.count - 1)]
        }
    }

    func executablePath(of pid: Int32) -> ProcessLookup<String> {
        state.withLock { state in
            state.calls[pid, default: Calls()].path += 1
            return state.scripts[pid]?.path ?? .refused
        }
    }

    func coreTicks() -> [CPUTicks]? {
        state.withLock { $0.ticks }
    }
}
