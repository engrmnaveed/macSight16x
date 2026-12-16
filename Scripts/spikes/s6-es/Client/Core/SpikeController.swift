// SPDX-License-Identifier: Apache-2.0

import EndpointSecurity
import Synchronization
#if SWIFT_PACKAGE
    @testable import S6Shared
#endif

/// Starts the two clients, asks again when the system refuses, and about once a minute makes the report and writes it.
///
/// The entry calls `tick` from one serial queue every 30 seconds, never from a handler. The control lock below keeps
/// the calls one at a time whoever makes them, so no call into the system runs at the same time as another on the same
/// client, as the system's call that ends a client requires. The handlers never take the control lock; it is taken
/// first and the state's lock inside it, never the other way round.
final class SpikeController<System: EndpointSystem, Sink: ReportSink>: Sendable {
    /// A refused client is asked for again after this long: a little under the timer's 30 seconds, so that a tick a
    /// little early or late still counts.
    static var retryNanoseconds: UInt64 {
        25_000_000_000
    }

    /// The report is made after this long: a little under a minute, so that it comes at every second tick.
    static var reportNanoseconds: UInt64 {
        55_000_000_000
    }

    private struct Control {
        var warmedUp = false
        var stopped = false
        var clients: [System.Client?] = Array(repeating: nil, count: ClientRole.ordered.count)
        var lastAttempt: [UInt64?] = Array(repeating: nil, count: ClientRole.ordered.count)
        var lastReport: UInt64?
        /// Whether the running file client has the watch list's home entries as mute targets.
        var homeTargetsInPlace = false
    }

    let state: SharedState
    private let system: System
    private let sink: Sink
    private let clock: any SpikeClock
    private let sampler: any CostSampler
    private let own: OwnIdentity?
    private let osVersion: OSVersionRecord
    private let buildStamp: UInt64
    private let started: ClockRecord
    /// The watch paths: the watch list's own, except in tests.
    private let watchPaths: [WatchPath]
    /// The warm-up (`Warmup.run`), run once before the first request for a client. A test hands in its own, to see
    /// when.
    private let warmUp: @Sendable () -> Void
    private let control = Mutex(Control())

    init(
        system seam: System,
        sink: Sink,
        clock: any SpikeClock,
        sampler: any CostSampler,
        own: OwnIdentity?,
        osVersion: OSVersionRecord,
        buildStamp: UInt64,
        capacities: Capacities = .standard,
        watchPaths: [WatchPath] = WatchList.paths,
        warmUp: @escaping @Sendable () -> Void = { Warmup.run() }
    ) {
        system = seam
        self.sink = sink
        self.clock = clock
        self.sampler = sampler
        self.own = own
        self.osVersion = osVersion
        self.buildStamp = buildStamp
        self.watchPaths = watchPaths
        self.warmUp = warmUp
        state = SharedState(capacities: capacities)
        started = ClockRecord(wallMs: clock.wallMilliseconds(), continuousNs: clock.continuousNanoseconds())
    }

    /// One step, at `now` on the continuous clock: the warm-up the first time, a request for each client that is not
    /// running and was not asked for lately, and the report when it is due.
    func tick(now: UInt64) {
        control.withLock { control in
            guard !control.stopped else {
                return
            }
            if !control.warmedUp {
                warmUp()
                control.warmedUp = true
            }
            for role in ClientRole.ordered where control.clients[role.position] == nil {
                if let last = control.lastAttempt[role.position], Self.elapsed(from: last, to: now) < Self
                    .retryNanoseconds
                {
                    continue
                }
                control.lastAttempt[role.position] = now
                control.clients[role.position] = start(role, now: now, control: &control)
            }
            if let last = control.lastReport, Self.elapsed(from: last, to: now) < Self.reportNanoseconds {
                return
            }
            control.lastReport = now
            minutePass(now: now, control: &control)
        }
    }

    /// Ends both clients and writes a last report. Every tick after it does nothing.
    func stop(now: UInt64) {
        control.withLock { control in
            guard !control.stopped else {
                return
            }
            control.stopped = true
            for role in ClientRole.ordered {
                if let client = control.clients[role.position] {
                    end(client, role)
                    control.clients[role.position] = nil
                }
            }
            control.homeTargetsInPlace = false
            minutePass(now: now, control: &control)
        }
    }

    /// Asks for one client and sets it up. Its first message cannot come before it subscribes, which is its last step,
    /// so its new start is counted before any message of it. A file client subscribes only once its target-path
    /// muting is inverted: without that, it would hear every file opened on the Mac.
    private func start(_ role: ClientRole, now: UInt64, control: inout Control) -> System.Client? {
        let handler = MessageHandler(
            role: role,
            state: state,
            own: own,
            clock: clock,
            started: started.continuousNs,
            watchPaths: watchPaths
        )
        let answer = system.newClient(role) { message in
            handler.handle(message)
        }
        let minute = MinuteClock.minute(start: started.continuousNs, now: now)
        state.withLock { $0.spike.noteStartAttempt(role, outcome: answer.outcome, minute: minute) }
        guard answer.outcome == .success, let client = answer.client else {
            return nil
        }
        if role == .files {
            guard system.clearTargetMutes(client) else {
                return refuse(client, role, .clearTargetMutes)
            }
            guard system.invertTargetMuting(client) else {
                return refuse(client, role, .invertTargetMutes)
            }
            let home = state.withLock { $0.home }
            let homeTargets = homeTargets(home)
            for target in WatchList.muteTargets(home: home, paths: watchPaths) {
                let added = system.muteTarget(client, target)
                state.withLock { state in
                    if !added {
                        state.spike.noteSetupRefusal(role, step: .addTargetMute)
                    } else if homeTargets.contains(target) {
                        state.run.homeTargetsAdded &+= 1
                    }
                }
            }
            control.homeTargetsInPlace = home != nil
        }
        guard system.subscribe(client, to: role.kinds) else {
            return refuse(client, role, .subscribe)
        }
        return client
    }

    private func refuse(_ client: System.Client, _ role: ClientRole, _ step: SetupStep) -> System.Client? {
        state.withLock { $0.spike.noteSetupRefusal(role, step: step) }
        end(client, role)
        return nil
    }

    /// Ends a client, and counts it when the system says it did not.
    private func end(_ client: System.Client, _ role: ClientRole) {
        guard !system.deleteClient(client) else {
            return
        }
        state.withLock { $0.spike.noteSetupRefusal(role, step: .endClient) }
    }

    /// The watch list's home entries, as mute targets. None without a home folder.
    private func homeTargets(_ home: HomeFolder?) -> [MuteTarget] {
        guard home != nil else {
            return []
        }
        let fixed = WatchList.muteTargets(home: nil, paths: watchPaths)
        return WatchList.muteTargets(home: home, paths: watchPaths).filter { !fixed.contains($0) }
    }

    /// Once a minute: the home entries' mute targets if a home folder has become known, a sample of the client's
    /// cost, and the report, made under the lock and written outside it.
    private func minutePass(now: UInt64, control: inout Control) {
        let minute = MinuteClock.minute(start: started.continuousNs, now: now)
        if !control.homeTargetsInPlace, let files = control.clients[ClientRole.files.position],
           let home = state.withLock({ $0.home })
        {
            for target in homeTargets(home) {
                let added = system.muteTarget(files, target)
                state.withLock { state in
                    if added {
                        state.run.homeTargetsAdded &+= 1
                    } else {
                        state.spike.noteSetupRefusal(.files, step: .addTargetMute)
                    }
                }
            }
            control.homeTargetsInPlace = true
        }
        let cost = sampler.sample()
        let context = ReportContext(
            osVersion: osVersion,
            buildStamp: buildStamp,
            written: ClockRecord(wallMs: clock.wallMilliseconds(), continuousNs: now),
            clientStarted: started
        )
        let clock = clock
        let report = state.withLock { state in
            let taken = clock.continuousNanoseconds()
            state.spike.noteCost(cost, minute: minute)
            var report = state.spike.report(context)
            report.run = state.run.record(homeKnown: state.home != nil)
            state.run.reportLockHeld.record(Self.elapsed(from: taken, to: clock.continuousNanoseconds()))
            return report
        }
        let outcome = save(report)
        state.withLock { $0.run.noteWrite(outcome) }
    }

    private func save(_ report: S6Report) -> ReportWriteOutcome {
        let bytes: [UInt8]
        do {
            bytes = try ReportFile.bytes(of: report)
        } catch {
            switch error {
            case .encodingFailed: return .encodingFailed
            case .tooLarge: return .tooLarge
            }
        }
        return sink.write(bytes)
    }

    private static func elapsed(from start: UInt64, to end: UInt64) -> UInt64 {
        end >= start ? end - start : 0
    }
}
