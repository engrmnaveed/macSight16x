// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightSampling
import Synchronization

/// System calls read from a script, for the reading rules. Each pid's records are given in the order the calls ask
/// for them, first records and rechecks alike; the last one repeats, and a pid with none has no process. A recheck
/// gives the record's start time unless its pid is in `rechecksWithoutStart`, as for another account's process. Every
/// value is made up.
final class ScriptedProcessCalls: ProcessCalls {
    struct Script {
        /// The process making the calls. Every made-up list here holds pid 1, so it stands in.
        var readerPID: Int32 = 1
        var pids: Result<PIDList, ReadFailure> = .success(PIDList(pids: [], isComplete: true))
        var records: [Int32: [Result<KernelProcessRecord, ReadFailure>]] = [:]
        var rechecksWithoutStart: Set<Int32> = []
        var paths: [Int32: Result<[UInt8], ReadFailure>] = [:]
        /// The identifiers the programs were built with: `ScriptedProcessCalls.build` for a pid with none here.
        var identifiers: [Int32: Result<UUID, ReadFailure>] = [:]
        var folders: [Int32: Result<[UInt8], ReadFailure>] = [:]
        var children: [Int32: Result<[Int32], ReadFailure>] = [:]
    }

    private struct State {
        var script: Script
        var recordReads: [Int32: Int] = [:]
        var firstRecords: [Int32: Int] = [:]
        var folderAsks: [Int32] = []
        var calls = 0
        var shortRecords = 0
        var pathReads = 0
        var programReads: [ProgramRead] = []

        /// The next record of a pid in the script.
        mutating func next(_ pid: Int32) -> Result<KernelProcessRecord, ReadFailure> {
            calls += 1
            guard let records = script.records[pid], let last = records.last else { return .failure(.gone) }
            let index = recordReads[pid, default: 0]
            recordReads[pid] = index + 1
            return index < records.count ? records[index] : last
        }
    }

    /// How many times each pid's first record, the one with the key, was read.
    var keyReads: [Int32: Int] {
        state.withLock { $0.firstRecords }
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

    func readerPID() -> Int32 {
        state.withLock { $0.script.readerPID }
    }

    func processIDs() -> Result<PIDList, ReadFailure> {
        state.withLock { state in
            state.calls += 1
            return state.script.pids
        }
    }

    func record(of pid: Int32) -> Result<KernelProcessRecord, ReadFailure> {
        state.withLock { state in
            state.firstRecords[pid, default: 0] += 1
            return state.next(pid)
        }
    }

    func recheck(of pid: Int32) -> Result<ProcessRecheck, ReadFailure> {
        state.withLock { state in
            let withStart = !state.script.rechecksWithoutStart.contains(pid)
            return state.next(pid).map { record in
                ProcessRecheck(
                    startMicroseconds: withStart ? record.key.startMicroseconds : nil,
                    parentPID: record.parentPID,
                    ownerUserID: record.ownerUserID,
                    name: record.name,
                    hasExited: record.hasExited
                )
            }
        }
    }

    func shortRecord(of pid: Int32) -> Result<ProcessRecheck, ReadFailure> {
        state.withLock { state in
            state.shortRecords += 1
            return state.next(pid).map { record in
                ProcessRecheck(
                    startMicroseconds: nil,
                    parentPID: record.parentPID,
                    ownerUserID: record.ownerUserID,
                    name: record.name,
                    hasExited: record.hasExited
                )
            }
        }
    }

    /// How many short records were read.
    var shortRecords: Int {
        state.withLock(\.shortRecords)
    }

    /// How many paths were read.
    var pathReads: Int {
        state.withLock(\.pathReads)
    }

    static let build = UUID(uuidString: "5A3F0000-0000-4000-8000-0000000000A1")!

    /// What was asked about programs, in order.
    enum ProgramRead: Equatable {
        case identifier(Int32)
        case path(Int32)
    }

    var programReads: [ProgramRead] {
        state.withLock(\.programReads)
    }

    func executablePath(of pid: Int32) -> Result<[UInt8], ReadFailure> {
        state.withLock { state in
            state.calls += 1
            state.pathReads += 1
            state.programReads.append(.path(pid))
            return state.script.paths[pid] ?? .failure(.gone)
        }
    }

    func programIdentifier(of pid: Int32) -> Result<UUID, ReadFailure> {
        state.withLock { state in
            state.calls += 1
            state.programReads.append(.identifier(pid))
            return state.script.identifiers[pid] ?? .success(Self.build)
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
