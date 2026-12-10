// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightSampling
import Synchronization

/// System calls read from a script, for the reading rules. Each pid's records are given in the order the calls ask
/// for them; the last one repeats, and a pid with none has no process. Every value is made up.
final class ScriptedProcessCalls: ProcessCalls {
    struct Script {
        var pids: Result<PIDList, ReadFailure> = .success(PIDList(pids: [], isComplete: true))
        var records: [Int32: [Result<KernelProcessRecord, ReadFailure>]] = [:]
        var paths: [Int32: Result<[UInt8], ReadFailure>] = [:]
        var folders: [Int32: Result<[UInt8], ReadFailure>] = [:]
        var children: [Int32: Result<[Int32], ReadFailure>] = [:]
    }

    private struct State {
        var script: Script
        var recordReads: [Int32: Int] = [:]
        var folderAsks: [Int32] = []
        var calls = 0
    }

    private let state: Mutex<State>

    init(_ script: Script) {
        state = Mutex(State(script: script))
    }

    /// The pids whose working folder was asked for, in order.
    var folderAsks: [Int32] {
        state.withLock { $0.folderAsks }
    }

    /// How many calls were made.
    var calls: Int {
        state.withLock { $0.calls }
    }

    /// Changes the script from now on: for a process that changes between two looks.
    func change(_ edit: (inout Script) -> Void) {
        state.withLock { edit(&$0.script) }
    }

    func processIDs() -> Result<PIDList, ReadFailure> {
        state.withLock { state in
            state.calls += 1
            return state.script.pids
        }
    }

    func record(of pid: Int32) -> Result<KernelProcessRecord, ReadFailure> {
        state.withLock { state in
            state.calls += 1
            guard let records = state.script.records[pid], let last = records.last else { return .failure(.gone) }
            let index = state.recordReads[pid, default: 0]
            state.recordReads[pid] = index + 1
            return index < records.count ? records[index] : last
        }
    }

    func executablePath(of pid: Int32) -> Result<[UInt8], ReadFailure> {
        state.withLock { state in
            state.calls += 1
            return state.script.paths[pid] ?? .failure(.gone)
        }
    }

    func workingDirectory(of pid: Int32) -> Result<[UInt8], ReadFailure> {
        state.withLock { state in
            state.calls += 1
            state.folderAsks.append(pid)
            return state.script.folders[pid] ?? .failure(.gone)
        }
    }

    func childIDs(of pid: Int32) -> Result<[Int32], ReadFailure> {
        state.withLock { state in
            state.calls += 1
            return state.script.children[pid] ?? .failure(.gone)
        }
    }
}

/// Made-up kernel records and the bytes of made-up paths.
enum Kernel {
    static func record(
        _ key: ProcessKey,
        parent: Int32 = 1,
        owner: UInt32 = Fixture.person,
        name: String = "example-tool",
        exited: Bool = false
    ) -> Result<KernelProcessRecord, ReadFailure> {
        .success(KernelProcessRecord(
            key: key,
            parentPID: parent,
            ownerUserID: owner,
            name: Array(name.utf8),
            hasExited: exited
        ))
    }

    static func bytes(_ text: String) -> Result<[UInt8], ReadFailure> {
        .success(Array(text.utf8))
    }

    /// A script with launchd and one more process of the person's, each with a path and the person's a folder.
    static func script(_ key: ProcessKey, parent: ProcessKey = Fixture.launchd) -> ScriptedProcessCalls.Script {
        var script = ScriptedProcessCalls.Script()
        script.pids = .success(PIDList(pids: [parent.pid, key.pid], isComplete: true))
        script.records[parent.pid] = [record(parent, parent: 0, owner: Fixture.other, name: "launchd")]
        script.records[key.pid] = [record(key, parent: parent.pid)]
        script.paths[parent.pid] = bytes("/opt/example/sbin/example-launcher")
        script.paths[key.pid] = bytes("/opt/example/bin/example-tool")
        script.folders[key.pid] = bytes("/Volumes/Projects/example")
        return script
    }
}
