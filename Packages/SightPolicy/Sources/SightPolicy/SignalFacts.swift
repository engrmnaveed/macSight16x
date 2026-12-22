// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the signals need to know that neither the flow's key nor the decision table says (policy-engine §4). Whoever
/// asks for the signals measures these; the evaluator reads no clock and keeps no count of its own. A fact that is not
/// known says so, and its signal then contributes nothing.
public struct SignalFacts: Sendable, Hashable, Codable {
    /// How many bytes the flow has sent so far: none when it starts, and more each time it is asked about in the middle
    /// (policy-engine §5).
    public var sentBytes: Observed<UInt64>

    /// How many different addresses on the local network the flow's actor has contacted in the last minute, the flow's
    /// own included.
    public var localDevicesInLastMinute: Observed<Int>

    /// Whether the screen is locked.
    public var screenIsLocked: Observed<Bool>

    /// How long nobody has used the Mac. A length of time and nothing else: never what was typed, clicked or shown.
    public var idleTime: Observed<Duration>

    /// Makes the facts.
    public init(
        sentBytes: Observed<UInt64>,
        localDevicesInLastMinute: Observed<Int>,
        screenIsLocked: Observed<Bool>,
        idleTime: Observed<Duration>
    ) {
        self.sentBytes = sentBytes
        self.localDevicesInLastMinute = localDevicesInLastMinute
        self.screenIsLocked = screenIsLocked
        self.idleTime = idleTime
    }
}
