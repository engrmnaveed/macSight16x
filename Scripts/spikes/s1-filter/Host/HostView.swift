// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The host's one window: fixed buttons, the state they leave, and the latest events. Plain system controls; it does
/// not look like, and must never be made to look like, a macOS prompt.
struct HostView: View {
    @Bindable var model: HostModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(model.facts.productName): spike S1 test host").font(.title2)
                Text("A watch-only test build. Not the product. Use it only on the test Mac, as the runbook says.")
                    .foregroundStyle(.secondary)
            }
            GroupBox("App group") {
                HStack {
                    Button("Ask for the app group's container") { model.checkGroupContainer() }
                    Text("Asking makes the container if it is not there, and macOS may ask you. Launching does not.")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
            GroupBox("System extension") {
                HStack {
                    Button("Activate") { model.activate() }
                    Button("Deactivate") { model.deactivate() }
                    Spacer()
                }
            }
            GroupBox("Filter configuration") {
                HStack {
                    Button("Enable filter") { model.enableFilter() }
                    Button("Disable filter") { model.disableFilter() }
                    Button("Remove configuration") { model.removeConfiguration() }
                    Spacer()
                    Text(filterState).foregroundStyle(.secondary)
                }
            }
            GroupBox("Scenario") {
                HStack {
                    Picker("Scenario", selection: $model.chosen) {
                        ForEach(Scenario.allCases.filter { $0 != .none }, id: \.self) { scenario in
                            Text(scenario.rawValue).tag(scenario)
                        }
                    }
                    .frame(maxWidth: 260)
                    Button("Start") { model.startScenario() }
                        .disabled(model.running != .none)
                    Button("End") { model.endScenario() }
                        .disabled(model.running == .none)
                    Spacer()
                    Text("Running: \(model.running.rawValue)").foregroundStyle(.secondary)
                }
            }
            GroupBox("Data mode: ten minutes, then off by itself") {
                HStack {
                    Picker("Mode", selection: $model.chosenMode) {
                        ForEach(DataMode.allCases.filter { $0 != .off }, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    // Wide enough for the longest name: two of them differ only at their end.
                    .frame(maxWidth: 320)
                    Picker("Scope", selection: $model.chosenScope) {
                        ForEach(DataScope.allCases, id: \.self) { scope in
                            Text(scope.rawValue).tag(scope)
                        }
                    }
                    .frame(maxWidth: 200)
                    Button("Set mode") { model.setChosenMode() }
                    Button("Mode off") { model.endMode() }
                    Spacer()
                    Text(modeLine).foregroundStyle(.secondary)
                }
            }
            GroupBox("Loopback rules") {
                HStack {
                    Button("Loopback rules on") { model.setLoopbackRules(true) }
                        .disabled(model.loopbackRequestPending)
                    Button("Loopback rules off") { model.setLoopbackRules(false) }
                        .disabled(model.loopbackRequestPending)
                    Spacer()
                    Text(loopbackLine).foregroundStyle(.secondary)
                }
            }
            GroupBox("Filter numbers") {
                HStack {
                    Button("Take snapshot") { model.takeSnapshot() }
                    Button("Reset counters") { model.resetCounters() }
                        .disabled(model.secondSnapshotPending)
                    Button("Save report") { model.saveReport() }
                    Spacer()
                    Text(snapshotLine).foregroundStyle(.secondary)
                }
            }
            GroupBox("Events, newest first") {
                let recent = Array(model.events.suffix(40).reversed())
                List(recent.indices, id: \.self) { index in
                    Text(line(for: recent[index])).font(.system(.body, design: .monospaced))
                }
                .frame(minHeight: 200)
            }
        }
        .padding(20)
        .frame(minWidth: 760, minHeight: 760)
    }

    private var modeLine: String {
        guard let last = model.snapshots.last else {
            return "At the last snapshot: none yet"
        }
        return "At the last snapshot: \(last.dataMode.rawValue) on \(last.dataScope.rawValue), "
            + "\(last.dataModeMsLeft / 1000) s left; \(last.data.newFlowsWatched) flows watched; "
            + "\(last.reports.statistics) statistics reports"
    }

    /// The filter's settings as its last snapshot reported them, never the host's own last request.
    private var loopbackLine: String {
        if model.loopbackRequestPending {
            return "Waiting for the filter's answer"
        }
        if let notice = model.loopbackNotice {
            return notice
        }
        guard let last = model.snapshots.last else {
            return "At the last snapshot: none yet"
        }
        return "At the last snapshot: settings \(last.settings.rawValue), error code \(last.settingsErrorCode), "
            + "\(last.settingsChanges) changes"
    }

    private var filterState: String {
        switch model.filterEnabled {
        case nil: "No configuration saved"
        case true?: "Enabled"
        case false?: "Disabled"
        }
    }

    private var snapshotLine: String {
        guard let last = model.snapshots.last else {
            return "No snapshot yet"
        }
        let outcomes = last.queuedRead.byName
        let second = model.secondSnapshotPending
            ? "A second snapshot follows \(HostWaits.secondSnapshotSeconds) s after the first; Reset counters waits "
            + "for it. "
            : ""
        return second + "Snapshots: \(model.snapshots.count). Last: process \(last.extensionPID), "
            + "\(last.flows.flows) flows, "
            + "handleNewFlow p99 at most \(last.newFlowNs.p99Ns) ns, max \(last.newFlowNs.maxNs) ns; "
            + "at flow time \(last.flowTime.hits) hits, \(last.flowTime.misses) misses, "
            + "\(last.flowTime.queueFull) with the queue full; "
            + "read in the background \(outcomes.reduce(0) { $0 &+ $1.identified }) identified, "
            + "\(outcomes.reduce(0) { $0 &+ $1.gone }) gone, "
            + "path read max \(last.pathReadNs.maxNs) ns, flow to read max \(last.flowToReadNs.maxNs) ns; "
            + "most calls at once \(last.newFlowCalls.peakInFlight); "
            + "data callbacks \(last.dataCallbacks), max \(last.dataCallbackNs.maxNs) ns; "
            + "reports \(last.reportNs.count), max \(last.reportNs.maxNs) ns"
            + (model.lastSavedFile.map { ". Saved \($0)" } ?? "")
    }

    private func line(for event: HostEvent) -> String {
        let seconds = Double(event.time.uptimeNs) / 1_000_000_000
        return String(format: "%10.3f s  ", seconds) + event.kind.rawValue
            + "  \(event.domain.rawValue) \(event.code) \(event.detail)"
    }
}
