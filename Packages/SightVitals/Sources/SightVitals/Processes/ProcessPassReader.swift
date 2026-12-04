// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore

/// One pass over the process list: lists every process, then reads each one it may.
///
/// With a user, only that user's processes are asked anything (`processIDs(ofUser:)`); every other listed process is
/// counted as not readable without a call, since the system would refuse it. A process already known costs one call,
/// its counters. A process not known yet (new, a pid given to a new process, or one that started another program)
/// costs four: its counters, who it is, its path, and its counters again. Those are kept only when both reads of the
/// counters found the same start time, so a pid that ended and was given to a new process during the read never mixes
/// the two. A process that ends during its read counts as exited; one the system refuses, as not readable.
enum ProcessPassReader {
    /// What became of one listed process.
    enum Outcome: Equatable {
        case read(ProcessCounters)
        case notReadable
        case exited
    }

    /// Reads the processes the system lists, or returns `nil` when a list could not be read.
    static func read(
        from system: any ProcessSystem,
        user: uid_t?,
        scope: ProcessUsageScope,
        cache: inout ProcessIdentityCache
    ) -> ProcessPass? {
        let ticks: Observed<[CPUTicks]> = system.coreTicks().map { .known($0) } ?? .unknown(.notReported)
        let time = system.now()
        guard let every = system.processIDs() else { return nil }
        var asked = Set(every.filter { $0 >= 0 })
        var notReadable = 0
        var exited = 0
        if let user {
            guard let own = system.processIDs(ofUser: user) else { return nil }
            let others = asked.subtracting(own)
            asked = Set(own.filter { $0 >= 0 })
            // A process that started after the first list is in the second, and is read. One of the person's own that
            // ended between the two is in neither the second list nor a third: it ended, and is counted so.
            let after = Set(system.processIDs() ?? every)
            notReadable = others.intersection(after).count
            exited = others.subtracting(after).count
        }
        var processes: [ProcessCounters] = []
        for pid in asked.sorted() {
            switch read(pid, from: system, cache: &cache) {
            case let .read(counters): processes.append(counters)
            case .notReadable: notReadable += 1
            case .exited: exited += 1
            }
        }
        cache.keep(only: Set(processes.map(\.key.pid)))
        return ProcessPass(
            scope: scope,
            processes: processes,
            notReadable: notReadable,
            exited: exited,
            coreTicks: ticks,
            time: time
        )
    }

    /// Reads one process.
    static func read(_ pid: Int32, from system: any ProcessSystem, cache: inout ProcessIdentityCache) -> Outcome {
        let usage: ProcessResourceUsage
        switch system.usage(of: pid) {
        case let .found(found) where !found.hasExited: usage = found
        case .found, .gone: return .exited
        case .refused, .failed: return .notReadable
        }
        if var held = cache.entry(for: pid, started: usage.started, executable: usage.executable) {
            if !held.path.isKnown {
                (held.path, held.app) = path(of: pid, from: system)
                cache.store(held, for: pid)
            }
            return .read(counters(held, usage))
        }
        return identify(pid, usage: usage, from: system, cache: &cache)
    }

    /// Reads who a process not held yet is, its path, and its counters again, and holds what it found.
    private static func identify(
        _ pid: Int32,
        usage: ProcessResourceUsage,
        from system: any ProcessSystem,
        cache: inout ProcessIdentityCache
    ) -> Outcome {
        let identity: ProcessIdentity
        switch system.identity(of: pid) {
        case let .found(found) where !found.isZombie: identity = found
        case .found, .gone: return .exited
        case .refused, .failed: return .notReadable
        }
        let (path, app) = path(of: pid, from: system)
        let confirmed: ProcessResourceUsage
        switch system.usage(of: pid) {
        case let .found(again) where again.started == usage.started && !again.hasExited: confirmed = again
        case .found, .gone: return .exited
        case .refused, .failed: return .notReadable
        }
        let entry = ProcessIdentityCache.Entry(
            started: confirmed.started,
            executable: confirmed.executable,
            key: identity.key,
            name: identity.name.map(ObservedString.init),
            path: path,
            app: app
        )
        cache.store(entry, for: pid)
        return .read(counters(entry, confirmed))
    }

    private static func counters(
        _ entry: ProcessIdentityCache.Entry,
        _ usage: ProcessResourceUsage
    ) -> ProcessCounters {
        ProcessCounters(
            key: entry.key,
            name: entry.name,
            path: entry.path,
            app: entry.app,
            cpuTime: usage.cpuTime,
            footprint: usage.footprint,
            diskRead: usage.diskRead,
            diskWritten: usage.diskWritten,
            energy: usage.energy,
            started: usage.started
        )
    }

    /// A process's path and app. A path the system did not give is unknown, and is asked again at the next pass.
    private static func path(of pid: Int32, from system: any ProcessSystem) -> (Observed<ObservedString>, AppBundle?) {
        guard case let .found(text) = system.executablePath(of: pid), !text.isEmpty else {
            return (.unknown(.notReported), nil)
        }
        let path = ObservedString(text)
        return (.known(path), AppBundle.containing(executable: path))
    }
}
