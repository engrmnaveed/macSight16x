// SPDX-License-Identifier: Apache-2.0

import Foundation
import NetworkExtension

/// Spike S1's content filter. It watches every flow and allows every one: it has no code path that can stop a flow
/// (WatchVerdict.swift, Scripts/check-watch-only).
///
/// `handleNewFlow` reads the flow's facts and its tokens' pids and pid versions (`FlowReading`), looks its processes up
/// in the flow-time cache under the `state` lock, queueing those it does not know, takes the lock again to count the
/// flow, and allows it with a report at its close. It does no I/O, does not log, and keeps nothing of the flow but
/// numbers, cases and buckets. It asks the kernel nothing about a process and makes no Dispatch call (rulings K1, K2):
/// Apple's published source shows that a pid-based `proc_*` call can wait, without interruption, for an exec that is
/// itself waiting for a path lookup to end, and that waking an idle queue makes a system call that allocates in the
/// kernel. The background reader takes the queue from a timer, every `BackgroundWork.readerIntervalMs` milliseconds.
/// That reader and everything else (the pass once a second, the summary in the unified log, the write probe, the XPC
/// service) run off the hot path, on `FilterCore.queue`.
/// The filter asks for no data, so the data callbacks are never called; if they were, they would allow the flow.
final class FilterDataProvider: NEFilterDataProvider {
    private let core = FilterCore()
    private var timers: [any DispatchSourceTimer] = []
    private var control: ControlListener?

    override func startFilter(completionHandler: @escaping (Error?) -> Void) {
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
        let control = ControlListener(core: core)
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
        switch WatchRule.verdict(for: facts) {
        case .allow:
            let verdict = NEFilterNewFlowVerdict.allow()
            verdict.shouldReport = true
            core.recordNewFlow(facts, inFlight: inFlight, began: began)
            return verdict
        }
    }

    override func handle(_ report: NEFilterReport) {
        core.recordReport(ReportFacts(
            event: Self.event(report.event),
            action: Self.action(report.action),
            key: report.flow.map { FlowKey(uuid: $0.identifier.uuid) },
            inboundByteCount: report.bytesInboundCount,
            outboundByteCount: report.bytesOutboundCount
        ))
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

    // The filter asks for no data, so the system should never call these. If it does, they count the call, read no
    // byte, and allow the flow.

    override func handleInboundData(
        from _: NEFilterFlow, readBytesStartOffset _: Int, readBytes _: Data
    ) -> NEFilterDataVerdict {
        core.countDataCallback()
        return .allow()
    }

    override func handleOutboundData(
        from _: NEFilterFlow, readBytesStartOffset _: Int, readBytes _: Data
    ) -> NEFilterDataVerdict {
        core.countDataCallback()
        return .allow()
    }

    override func handleInboundDataComplete(for _: NEFilterFlow) -> NEFilterDataVerdict {
        core.countDataCallback()
        return .allow()
    }

    override func handleOutboundDataComplete(for _: NEFilterFlow) -> NEFilterDataVerdict {
        core.countDataCallback()
        return .allow()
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
