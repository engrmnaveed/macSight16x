// SPDX-License-Identifier: Apache-2.0

import Foundation
import NetworkExtension

/// Spike S1's content filter. It watches every flow and lets every one go: it has no code path that can stop a flow
/// (WatchVerdict.swift, DataVerdicts.swift, Scripts/check-watch-only).
///
/// `handleNewFlow` reads the flow's facts and its tokens' pids and pid versions (`FlowReading`), looks its processes up
/// in the flow-time cache under the `state` lock, queueing those it does not know, reads the data mode in force under
/// its own lock, takes the `state` lock again to count the flow, and lets it go with a report at its close: allowed
/// outright, or, in a data mode and its scope, with its data shown to the filter (`DataVerdicts.newFlow`). In a
/// statistics mode the system is also asked to report the flow while it is open (`DataVerdicts.setRate`). It does no
/// I/O, does not log, and keeps nothing of the flow but numbers, cases and buckets. It asks the kernel nothing about a
/// process and makes no Dispatch call (rulings K1, K2): Apple's published source shows that a pid-based `proc_*` call
/// can wait, without interruption, for an exec that is itself waiting for a path lookup to end, and that waking an idle
/// queue makes a system call that allocates in the kernel. The background reader takes the queue from a timer, every
/// `BackgroundWork.readerIntervalMs` milliseconds. That reader and everything else (the pass once a second, the summary
/// in the unified log, the write probe, the XPC service) run off the hot path, on `FilterCore.queue`.
/// While no data mode has been set, the filter asks for no data, so the data callbacks are not called. In a mode they
/// count and pass every byte they are shown (below). After a mode ends, a flow it watched is still called at the next
/// chunk of each direction it watched, and the mode in force then answers it: passed with that mode's next peek if
/// that mode watches every chunk of that direction of the flow's port and transport (the flow stays watched), and
/// otherwise passed with the rest of the flow allowed.
final class FilterDataProvider: NEFilterDataProvider {
    private let core = FilterCore()
    private var timers: [any DispatchSourceTimer] = []
    private var control: ControlListener?

    override func startFilter(completionHandler: @escaping (Error?) -> Void) {
        // A start ends any data mode too: a host connected before a stop can still set one on this provider (a
        // connection accepted earlier outlives the listener), and a start begins with none.
        core.endDataMode()
        let finish = StartCompletion(completionHandler)
        apply(FilterRules.settings()) { [core] error in
            // Refused loopback rules leave the system's default settings in place, which send every flow but loopback
            // to the filter. The filter starts anyway, rather than fail its start over rules it uses only to watch.
            core.noteSettings(
                error == nil ? .loopbackRules : .rulesRefused,
                errorCode: error.map { Int64(($0 as NSError).code) } ?? 0
            )
            finish.call(nil)
        }
        startWorkOffTheHotPath()
    }

    private func startWorkOffTheHotPath() {
        // A start after a stop in the same process begins from nothing.
        stopWorkOffTheHotPath()
        let own = OwnSignature.read()
        let hostIdentifier = own.identifier.flatMap { identifier in
            identifier.hasSuffix(PeerRequirement.filterSuffix)
                ? String(identifier.dropLast(PeerRequirement.filterSuffix.utf8.count))
                : nil
        }
        core.queue.async { [core] in
            core.runSandboxProbe(team: own.team, hostIdentifier: hostIdentifier)
        }
        timers = [
            repeating(
                every: .milliseconds(BackgroundWork.readerIntervalMs), leeway: .milliseconds(1)
            ) { [core] in core.readQueued() },
            repeating(every: .seconds(1), leeway: .milliseconds(250)) { [core] in core.identifyPending() },
            repeating(every: .seconds(60), leeway: .milliseconds(250)) { [core] in core.logSummary() },
        ]
        let control = ControlListener(core: core, rules: SettingsSwitch(provider: self, core: core))
        control.start(own: own)
        self.control = control
    }

    private func repeating(
        every interval: DispatchTimeInterval,
        leeway: DispatchTimeInterval,
        _ work: @escaping @Sendable () -> Void
    ) -> any DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: core.queue)
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: leeway)
        timer.setEventHandler(handler: work)
        timer.resume()
        return timer
    }

    private func stopWorkOffTheHotPath() {
        timers.forEach { $0.cancel() }
        timers = []
        control?.stop()
        control = nil
    }

    override func stopFilter(with _: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        // A stop ends any data mode, so that a start of this same provider keeps none of its time.
        core.endDataMode()
        stopWorkOffTheHotPath()
        core.logSummary()
        completionHandler()
    }

    override func handleNewFlow(_ flow: NEFilterFlow) -> NEFilterNewFlowVerdict {
        let began = uptimeNanoseconds()
        let inFlight = core.newFlowCalls.begin()
        defer { core.newFlowCalls.end() }
        var facts = FlowReading.facts(of: flow)
        facts.identity = core.identify(facts, began: began)
        switch WatchRule.verdict(for: facts, in: core.modeNow()) {
        case let .allow(rate):
            let verdict = NEFilterNewFlowVerdict.allow()
            verdict.shouldReport = true
            DataVerdicts.setRate(rate, on: verdict)
            core.recordNewFlow(facts, inFlight: inFlight, began: began, watched: nil, reporting: rate)
            return verdict
        case let .watchData(plan, rate):
            let verdict = DataVerdicts.newFlow(watching: plan)
            verdict.shouldReport = true
            DataVerdicts.setRate(rate, on: verdict)
            core.recordNewFlow(facts, inFlight: inFlight, began: began, watched: plan, reporting: rate)
            return verdict
        }
    }

    /// A report of a flow: at its close, and in a statistics mode while it is open. Counted, and nothing else: a report
    /// takes no verdict, and none is given here.
    override func handle(_ report: NEFilterReport) {
        let began = uptimeNanoseconds()
        core.recordReport(
            ReportFacts(
                event: Self.event(report.event),
                action: Self.action(report.action),
                key: report.flow.map { FlowKey(uuid: $0.identifier.uuid) },
                inboundByteCount: report.bytesInboundCount,
                outboundByteCount: report.bytesOutboundCount
            ),
            began: began
        )
    }

    private static func event(_ event: NEFilterReport.Event) -> ReportFacts.Event {
        switch event {
        case .newFlow: .newFlow
        case .dataDecision: .dataDecision
        case .flowClosed: .flowClosed
        case .statistics: .statistics
        @unknown default: .other
        }
    }

    private static func action(_ action: NEFilterAction) -> ReportFacts.Action {
        switch action {
        case .allow: .allow
        case .filterData: .filterData
        default: .other
        }
    }

    // The data callbacks, called only for the flows a data mode watched. Each takes the flow's identifier and hands the
    // chunk on (`DataCallbacks.record`): under the `state` lock, one lookup in the flow table and counts, with the
    // answer of the mode in force. A chunk is counted by its length; its bytes are read only when it is the first
    // outbound chunk of a flow the first-bytes mode watched, and then only its first five (`ChunkHead`), of which the
    // reading looks at bytes 0, 3 and 4 (`FirstChunk.of`). Every verdict comes from the one helper, `DataVerdicts`,
    // which is given the chunk's length and never the chunk: every byte shown passed with the next asked for, or the
    // rest of the flow allowed. The complete callbacks take only the rate from the answer: whatever it was, they allow
    // the rest of the flow.

    override func handleInboundData(
        from flow: NEFilterFlow, readBytesStartOffset _: Int, readBytes: Data
    ) -> NEFilterDataVerdict {
        let began = uptimeNanoseconds()
        let key = FlowKey(uuid: flow.identifier.uuid)
        let shown = readBytes.count
        let step = core.recordData(.inbound, key: key, chunk: readBytes, began: began)
        return DataVerdicts.chunk(shown, step)
    }

    override func handleOutboundData(
        from flow: NEFilterFlow, readBytesStartOffset _: Int, readBytes: Data
    ) -> NEFilterDataVerdict {
        let began = uptimeNanoseconds()
        let key = FlowKey(uuid: flow.identifier.uuid)
        let shown = readBytes.count
        let step = core.recordData(.outbound, key: key, chunk: readBytes, began: began)
        return DataVerdicts.chunk(shown, step)
    }

    override func handleInboundDataComplete(for flow: NEFilterFlow) -> NEFilterDataVerdict {
        let began = uptimeNanoseconds()
        let key = FlowKey(uuid: flow.identifier.uuid)
        let step = core.recordData(.inboundComplete, key: key, chunk: Data(), began: began)
        return DataVerdicts.allowRest(reporting: step.rate)
    }

    override func handleOutboundDataComplete(for flow: NEFilterFlow) -> NEFilterDataVerdict {
        let began = uptimeNanoseconds()
        let key = FlowKey(uuid: flow.identifier.uuid)
        let step = core.recordData(.outboundComplete, key: key, chunk: Data(), began: began)
        return DataVerdicts.allowRest(reporting: step.rate)
    }
}

/// Applies the filter's settings again at the host's request, with the loopback rules or without them (ruling L-5,
/// question 11). The filter starts with them, as in part 1, and a filter that starts again has them again.
///
/// Unchecked: its two stored values (the provider, held weakly, and the core) are set once, when it is made, and only
/// read after; it calls nothing on the provider but `apply(_:completionHandler:)`, and makes that call on
/// `FilterCore.queue`. That serial queue orders the calls to `apply`, not the applies themselves:
/// `applySettings:completionHandler:` completes later, so two requests can be in flight together and complete in
/// either order, and `startFilter`'s own `apply` is not made on that queue at all. What is recorded (`settings`,
/// `settingsErrorCode`) is whichever completion arrived last, and each reply says only how its own request went. The
/// SDK marks the provider not sendable and gives `applySettings:completionHandler:` no rule about the thread it is
/// called on or about calling it while the filter runs (`NEFilterDataProvider.h`): that it may be is **Verify**
/// (session 2b). A refusal is recorded (`SettingsOutcome.changeRefused`, with its error code), and the reply says no.
final class SettingsSwitch: @unchecked Sendable {
    private weak var provider: NEFilterDataProvider?
    private let core: FilterCore

    init(provider: NEFilterDataProvider, core: FilterCore) {
        self.provider = provider
        self.core = core
    }

    /// Applies the settings with the loopback rules (`enabled`) or without them, and calls `done` with whether the
    /// system took them.
    func apply(withLoopbackRules enabled: Bool, done: @escaping @Sendable (Bool) -> Void) {
        core.queue.async { [self] in
            guard let provider else {
                done(false)
                return
            }
            provider.apply(FilterRules.settings(withLoopbackRules: enabled)) { [core] error in
                core.noteSettingsChange(
                    error == nil ? (enabled ? .loopbackRules : .withoutLoopbackRules) : .changeRefused,
                    errorCode: error.map { Int64(($0 as NSError).code) } ?? 0
                )
                done(error == nil)
            }
        }
    }
}

/// The completion handler `startFilter` is given, called exactly once whichever way the start goes.
private final class StartCompletion: @unchecked Sendable {
    // Unchecked: the handler is only read, under `lock`, and called once; the system gives no guarantee that it is
    // Sendable, but it is documented as callable from any thread.
    private let lock = NSLock()
    private var handler: ((Error?) -> Void)?

    init(_ handler: @escaping (Error?) -> Void) {
        self.handler = handler
    }

    func call(_ error: Error?) {
        let pending = lock.withLock {
            let taken = handler
            handler = nil
            return taken
        }
        pending?(error)
    }
}
