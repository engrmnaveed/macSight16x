// SPDX-License-Identifier: Apache-2.0

/// A subscription to the energy counters of the Mac's components. It is dropped, and another made, when a report on it
/// does not have what the source counts on.
struct EnergySubscription: Sendable {
    private let read: ReportLibrary.Reader
    /// The report made when the subscription was.
    let first: EnergyReport

    /// The parts that gave a counter that can be used when the subscription was made, each with how many it gave.
    var channels: [PowerComponent: Int] {
        first.channels
    }

    /// Subscribes to the channels in the project's table, and to no other, and makes one report to see what they give.
    init(from subscribe: ReportLibrary.Opener) throws(ReportFailure) {
        read = try subscribe(PowerComponent.group) { PowerComponent(channelNamed: $0) != nil }
        guard let given = read() else { throw .refused }
        first = EnergyReport(given)
        guard !first.channels.isEmpty else { throw .noFigures }
    }

    /// The counters as they are now, or `nil` when the system makes no report.
    func report() -> EnergyReport? {
        read().map(EnergyReport.init)
    }
}
