// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// A thing System says once at the top, in neutral color (F7).
public enum SystemNotice: Sendable, Codable, Hashable {
    /// This Mac has no connection; vitals keep running. The time it lost its connection, when known, is also said in
    /// the network panel.
    case offline(since: Date?)
    /// Protection is off, so the top users are listed by app, not by agent.
    case protectionOff
}

/// Which panel, in the order the frames draw them.
public enum SystemPanelKind: String, Sendable, Codable, Hashable, CaseIterable {
    case cpu
    case memory
    case network
    case disk
    case battery
    case sensors
    case gpu
}

/// Everything System's overview draws (B16, F7): the panels, the table of top users, what to say once, and the
/// moment and range they show.
///
/// The view takes only this and callbacks, never a provider. Pull request C fills it from the sampler, the metrics
/// store and the per-process sampler; the previews fill it from `SystemSamples`. "Now" is given, never read from a
/// clock, so a preview, a test or demo mode shows exactly one moment.
///
/// What a chart says under itself ("Recorded since 9:14 AM", the breaks VoiceOver reads) is worked out from each line's
/// `ChartNote` and `now` every time the view draws. The notes themselves are the feed's: it makes them again at least
/// once a minute while the view is shown, not only when a reading arrives, and publishes the overview again with them
/// (the view asks for that with `onRefresh`), so a source that has stopped says so within a minute.
public struct SystemOverview: Sendable, Codable, Hashable {
    /// The moment the overview shows: every chart ends here.
    public let now: Date

    /// How much history each chart shows: the toolbar's range, shared by every chart.
    public let range: ChartRange

    /// The CPU panel, or `nil` when it is not drawn.
    public let cpu: SystemCPUPanel?

    /// The memory panel, or `nil` when it is not drawn.
    public let memory: SystemMemoryPanel?

    /// The network panel, or `nil` when it is not drawn.
    public let network: SystemNetworkPanel?

    /// The disk panel, or `nil` when it is not drawn.
    public let disk: SystemDiskPanel?

    /// The battery panel, or `nil` when it is not drawn: a Mac without a battery has none.
    public let battery: SystemBatteryPanel?

    /// The Sensors panel, or `nil` when there is no source for it.
    public let sensors: SystemSensorsPanel?

    /// The GPU panel, or `nil` when there is no source for it.
    public let gpu: SystemGPUPanel?

    /// The table of top users, shown from 4×; `nil` with no per-process provider at all, `.unknown(.notReported)`
    /// before its first pass, `.unknown(.notCovered)` where it cannot be read.
    public let topUsers: Observed<SystemTopUsers>?

    /// What to say once at the top, in order.
    public let notices: [SystemNotice]

    /// Whether nothing has been recorded yet: the sentence "Collecting. Charts fill in as the minutes pass." shows
    /// under the grid (F7, empty).
    public let isCollecting: Bool

    /// Makes an overview.
    public init(
        now: Date,
        range: ChartRange,
        cpu: SystemCPUPanel?,
        memory: SystemMemoryPanel?,
        network: SystemNetworkPanel?,
        disk: SystemDiskPanel?,
        battery: SystemBatteryPanel?,
        sensors: SystemSensorsPanel? = nil,
        gpu: SystemGPUPanel? = nil,
        topUsers: Observed<SystemTopUsers>?,
        notices: [SystemNotice] = [],
        isCollecting: Bool = false
    ) {
        self.now = now
        self.range = range
        self.cpu = cpu
        self.memory = memory
        self.network = network
        self.disk = disk
        self.battery = battery
        self.sensors = sensors
        self.gpu = gpu
        self.topUsers = topUsers
        self.notices = notices
        self.isCollecting = isCollecting
    }

    /// The window every chart draws: the range, ending now.
    public var window: DateInterval {
        range.window(endingAt: now)
    }

    /// The panels that are drawn, in the frames' order: one a source gave, whose hardware is on this Mac. A source
    /// that says it is not on this Mac has no panel; one unavailable for any other cause keeps its panel, which says
    /// so. Sensors and GPU read interfaces macOS does not document: they go when nothing in them can be read, whatever
    /// the cause (`docs/decisions.md` #42).
    public var panels: [SystemPanelKind] {
        SystemPanelKind.allCases.filter { kind in
            switch kind {
            case .cpu: cpu.map { !$0.usage.now.isAbsentFromThisMac } ?? false
            case .memory: memory.map { !$0.usage.now.isAbsentFromThisMac } ?? false
            case .network: network.map { !($0.received.now.isAbsentFromThisMac && $0.sent.now.isAbsentFromThisMac) }
                ?? false
            case .disk: disk.map { !$0.free.isAbsentFromThisMac } ?? false
            case .battery: battery.map { !$0.charge.now.isAbsentFromThisMac } ?? false
            case .sensors: sensors?.isDrawn ?? false
            case .gpu: gpu?.isDrawn ?? false
            }
        }
    }
}

extension VitalMetric {
    /// Whether the source cannot read the metric, whatever the cause.
    var isUnavailable: Bool {
        if case .unavailable = availability {
            return true
        }
        return false
    }

    /// Whether the source says this Mac has no such hardware: its panel is not drawn.
    var isAbsentFromThisMac: Bool {
        availability == .unavailable(.notOnThisMac)
    }
}
