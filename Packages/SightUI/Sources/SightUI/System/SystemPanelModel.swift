// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What one System panel draws and says, worked out from its input and the formatter, so the words and the numbers
/// are checked by tests that never draw (`SystemPanelModelTests`) and one view draws every panel.
struct SystemPanelModel: Identifiable {
    /// What the panel's source lets it show.
    enum State: Hashable {
        /// Its source has not answered yet: skeletons at the panel's final size, never a spinner (F7).
        case loading
        /// Its source cannot read on this Mac, and why when it says: "Unavailable", and the cause in the chart's place.
        case unavailable(VitalUnavailableReason?)
        /// Values and lines, each in its own state.
        case normal
    }

    /// One app or lone process in the panel's list.
    struct Row: Identifiable {
        let id: ProcessList.RowID
        let name: String
        let isApp: Bool
        let figure: VitalReadout
        let spoken: SpokenElement
    }

    /// What stands where the panel lists the apps that use the most.
    enum Users {
        /// Up to three rows. The caption says what the figure is, where the panel does (the battery's "Power").
        case rows([Row], caption: String?)
        /// Nothing has been read yet: skeleton rows.
        case notRead
        /// The per-process figures cannot be read.
        case unavailable
        /// One sentence in place of a list: the network panel's.
        case sentence(String)
    }

    /// A bar beside the disk panel's second line.
    struct Bar: Hashable {
        /// The share used, from 0 to 1.
        let used: Double
        let spoken: SpokenElement
    }

    /// The network panel's two rates.
    struct Rates {
        let received: VitalReadout
        let sent: VitalReadout
    }

    let id: SystemPanelKind
    let label: String
    let state: State
    /// The value, or what stands in its place. `nil` for the network panel, which has two (`rates`).
    let value: VitalReadout?
    /// The network panel's received and sent rates.
    let rates: Rates?
    /// The second line, after the value: "load 2.41".
    let detail: String?
    let bar: Bar?
    let lines: [SystemChartLine]
    let scale: SparklineScale
    let keys: [SystemChartKey]
    /// What the chart says about history it cannot draw, from the first line that says anything.
    let caption: String?
    /// Whether any line of the chart has a break.
    let hasBreaks: Bool
    /// "No connection since 10:01", under the network panel's chart while the Mac is offline.
    let offlineLine: String?
    let headerSpoken: SpokenElement
    let chartSpoken: SpokenElement
    /// The chart for Audio Graphs.
    let audio: SystemChartDescriptor
    let users: Users?
    /// Whether the panel opens a detail page: the CPU panel's.
    let opensDetail: Bool
    /// The sentence in an unavailable panel's chart place: the cause, or "Not available."
    let unavailableNote: String?
    /// The help tag of the value when the source gives a cause.
    let help: String?

    /// Makes a panel. What a panel does not have is left out: its value or rates, its second line, its bar, its keys.
    init(
        id: SystemPanelKind,
        label: String,
        state: State,
        header: Header,
        chart: Chart,
        notes: Notes,
        spoken: Spoken,
        users: Users?,
        opensDetail: Bool = false
    ) {
        self.id = id
        self.label = label
        self.state = state
        value = header.value
        rates = header.rates
        detail = header.detail
        bar = header.bar
        help = header.help
        lines = chart.lines
        scale = chart.scale
        keys = chart.keys
        caption = notes.caption
        hasBreaks = notes.hasBreaks
        offlineLine = notes.offlineLine
        unavailableNote = notes.unavailableNote
        headerSpoken = spoken.header
        chartSpoken = spoken.chart
        audio = spoken.audio
        self.users = users
        self.opensDetail = opensDetail
    }

    /// What a panel's header draws.
    struct Header {
        var value: VitalReadout?
        var rates: Rates?
        var detail: String?
        var bar: Bar?
        var help: String?
    }

    /// What a panel's chart draws.
    struct Chart {
        let lines: [SystemChartLine]
        let scale: SparklineScale
        var keys: [SystemChartKey] = []
    }

    /// What is said under a panel's chart, and in its place when its source cannot be read.
    struct Notes {
        var caption: String?
        var hasBreaks = false
        var offlineLine: String?
        var unavailableNote: String?
    }

    /// What VoiceOver and Audio Graphs get.
    struct Spoken {
        let header: SpokenElement
        let chart: SpokenElement
        let audio: SystemChartDescriptor
    }
}

extension SystemPanelModel.State {
    /// What the sources behind a panel (or the CPU detail) say about whether they can read: loading while none has
    /// answered, unavailable when every one says it cannot (with the first's cause), otherwise normal.
    init(_ availabilities: [VitalAvailability]) {
        if availabilities.allSatisfy({ $0 == .notAnsweredYet }) {
            self = .loading
            return
        }
        var reasons: [VitalUnavailableReason?] = []
        for availability in availabilities {
            if case let .unavailable(reason) = availability {
                reasons.append(reason)
            }
        }
        guard reasons.count == availabilities.count, let first = reasons.first else {
            self = .normal
            return
        }
        self = .unavailable(first)
    }
}

extension SystemPanelModel {
    /// The panel of a kind for an overview, or `nil` when there is none.
    static func make(_ kind: SystemPanelKind, in overview: SystemOverview, formatter: SightFormatter) -> Self? {
        let context = SystemPanelContext(overview: overview, formatter: formatter)
        switch kind {
        case .cpu: return overview.cpu.map { context.cpu($0) }
        case .memory: return overview.memory.map { context.memory($0) }
        case .network: return overview.network.map { context.network($0) }
        case .disk: return overview.disk.map { context.disk($0) }
        case .battery: return overview.battery.map { context.battery($0) }
        }
    }

    /// The panels an overview draws, in the frames' order.
    static func all(in overview: SystemOverview, formatter: SightFormatter) -> [Self] {
        overview.panels.compactMap { make($0, in: overview, formatter: formatter) }
    }

    /// The words under the grid: the panels' captions, once when every panel that has one says the same. Otherwise
    /// each caption stays under its own chart.
    static func captions(of panels: [Self]) -> (shared: String?, own: [SystemPanelKind: String]) {
        let said = panels.compactMap { panel in panel.caption.map { (panel.id, $0) } }
        guard said.count > 1, Set(said.map(\.1)).count == 1 else {
            return (nil, Dictionary(uniqueKeysWithValues: said))
        }
        return (said[0].1, [:])
    }
}
