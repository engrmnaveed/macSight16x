// SPDX-License-Identifier: Apache-2.0

/// A subscription to the energy counters of the Mac's components. It is dropped, and another made, once a report on it
/// lacks a part it had when it was made.
struct EnergySubscription: Sendable {
    private let read: ReportLibrary.Reader
    /// The parts that gave a counter that can be used when the subscription was made.
    let components: Set<PowerComponent>

    /// Subscribes to the channels in the project's table, and to no other, and makes one report to see what they give.
    init(from subscribe: ReportLibrary.Opener) throws(ReportFailure) {
        read = try subscribe(PowerComponent.group) { PowerComponent(channelNamed: $0) != nil }
        guard let channels = read() else { throw .refused }
        components = EnergyReport(channels).components
        guard !components.isEmpty else { throw .noFigures }
    }

    /// The counters as they are now, or `nil` when the system makes no report.
    func report() -> EnergyReport? {
        read().map(EnergyReport.init)
    }
}
