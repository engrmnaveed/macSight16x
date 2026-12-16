// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The fixed scenarios of the S1 runbook. The host marks one as running; the filter's snapshots say which it was.
enum Scenario: String, ReportEnum {
    case none
    case idle
    case safari
    case firefox
    case chrome
    case commandLine
    case dscacheutil
    case labNames
    case labLoopback
    case networkQuality
    case coexistence
    case crash
    case hang
    case replace
    case beforeLogin
    case otherAccount
    case codingAgent

    /// The scenario of that name, if it is one of the fixed names. Text that is not one is refused, never kept.
    static func named(_ name: String) -> Scenario? {
        allCases.first { $0.rawValue == name }
    }
}

/// What happened in the host, as a fixed name. An event's code and detail say the rest, as numbers.
enum HostEventKind: String, ReportEnum {
    case hostStarted
    case extensionNotEmbedded
    /// `code` is 1 when the system gave the host the app group's container, `detail` 1 when its path holds the team's
    /// prefix (question 21, AG-3).
    case appGroupContainer
    /// The button for the app group's container was pressed in a build with no team, which names no group to ask for.
    case appGroupNotAsked
    case activationRequested
    case activationNeedsApproval
    /// `code` is the bundle version of the extension in place, `detail` the one replacing it (`BuildStamp.number`).
    case activationReplacing
    case activationCompleted
    case activationCompletesAfterRestart
    case activationFailed
    case deactivationRequested
    case deactivationNeedsApproval
    case deactivationCompleted
    case deactivationCompletesAfterRestart
    case deactivationFailed
    case filterLoadFailed
    /// `code` is 1 when a saved filter configuration exists, `detail` 1 when it is enabled.
    case filterStatus
    case filterEnableSaved
    case filterEnableFailed
    case filterDisableSaved
    case filterDisableFailed
    case filterRemoved
    case filterRemoveFailed
    /// The system said the configuration changed. `code` is 1 when it is enabled.
    case filterConfigurationChanged
    case peerCheckUnavailable
    case connectionInterrupted
    case connectionInvalidated
    case snapshotReceived
    case snapshotFailed
    case countersReset
    case countersResetFailed
    case scenarioStarted
    case scenarioEnded
    case scenarioMarkFailed
    case reportSaved
    case reportSaveFailed
    /// The filter set a data mode for ten minutes, or ended one (`off`). `code` is the mode's place in
    /// `DataMode.allCases`, `detail` the scope's in `DataScope.allCases`.
    case modeSet
    /// The filter did not set the mode asked for, or could not be reached; `code` and `detail` as for `modeSet`.
    case modeSetFailed
    /// The filter applied its settings again. `code` is 1 with the loopback rules, 0 without them.
    case loopbackRulesSet
    /// The settings asked for were refused, or the filter could not be reached; `code` as for `loopbackRulesSet`.
    case loopbackRulesFailed
    /// No reply to a request for the loopback rules came within the host's wait, so the host stopped waiting and
    /// enabled its buttons again; `code` as for `loopbackRulesSet`. A reply that comes later is recorded as usual.
    case loopbackRulesNoReply
    /// The host's second snapshot, taken by itself ten seconds after a snapshot asked for in its window (piece E2),
    /// received and kept in the report after it. `code` is its number of flows, as for `snapshotReceived`; `detail` is
    /// 1 when it came after the host had stopped waiting for it.
    case followUpSnapshotReceived
    /// The second snapshot could not be read, or the filter could not be reached.
    case followUpSnapshotFailed
    /// No reply to the second snapshot came within the host's wait; the host stopped waiting.
    case followUpSnapshotNoReply
}

/// Which family an error code comes from.
enum ErrorDomainKind: String, ReportEnum {
    case none
    case systemExtension
    case networkExtensionFilter
    case cocoa
    case posix
    case mach
    case xpc
    case other
}

/// One event in the host, with the time on three clocks and numbers only.
struct HostEvent: ReportRecord {
    var kind: HostEventKind
    var time: ClockReading
    var domain = ErrorDomainKind.none
    var code: Int64 = 0
    var detail: Int64 = 0
    var scenario = Scenario.none
}

/// The file the host saves: its events and the filter's snapshots. Numbers and fixed cases (`ReportRecord`), and from
/// format 4 one kind of observed text, in the snapshots: the `chrome` bucket's program names (`chromePrograms`).
struct HostReport: ReportRecord {
    var format = ReportFormat.version
    var osVersion = OSVersionRecord()
    var hostBuild: BuildStamp?
    var saved = ClockReading()
    var events: [HostEvent] = []
    var snapshots: [FilterSnapshot] = []
}
