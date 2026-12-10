// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightNet

// The byte each value of the model takes in the decision table, format version 1. The numbers are fixed with the
// version: a code keeps its number, and zero is never a code, so a byte left at zero never reads as one.

extension Mode {
    var tableCode: UInt8 {
        switch self {
        case .watch: 1
        case .guard: 2
        case .lockdown: 3
        }
    }

    init?(tableCode: UInt8) {
        guard let mode = Self.allCases.first(where: { $0.tableCode == tableCode }) else { return nil }
        self = mode
    }
}

extension Verdict {
    /// One more than the verdict's rank: Pass 1, Note 2, Hold 3, Stop 4.
    var tableCode: UInt8 {
        UInt8(rank + 1)
    }

    init?(tableCode: UInt8) {
        guard let verdict = Self.allCases.first(where: { $0.tableCode == tableCode }) else { return nil }
        self = verdict
    }
}

extension Direction {
    var tableCode: UInt8 {
        switch self {
        case .outbound: 1
        case .inbound: 2
        }
    }

    init?(tableCode: UInt8) {
        guard let direction = Self.allCases.first(where: { $0.tableCode == tableCode }) else { return nil }
        self = direction
    }
}

extension OnNew {
    var tableCode: UInt8 {
        switch self {
        case .scored: 1
        case .note: 2
        case .hold: 3
        case .stop: 4
        }
    }

    init?(tableCode: UInt8) {
        guard let onNew = Self.allCases.first(where: { $0.tableCode == tableCode }) else { return nil }
        self = onNew
    }
}

extension PresetKey {
    var tableCode: UInt8 {
        switch self {
        case .codingAgent: 1
        case .modelOnly: 2
        case .trusted: 3
        case .assistantBot: 4
        case .custom: 5
        }
    }

    init?(tableCode: UInt8) {
        guard let preset = Self.allCases.first(where: { $0.tableCode == tableCode }) else { return nil }
        self = preset
    }
}

extension MatchRule {
    var tableCode: UInt8 {
        switch self {
        case .codeSignature: 1
        case .executablePath: 2
        }
    }

    init?(tableCode: UInt8) {
        guard let rule = Self.allCases.first(where: { $0.tableCode == tableCode }) else { return nil }
        self = rule
    }
}

extension PolicySettings.TimeoutVerdict {
    var tableCode: UInt8 {
        switch self {
        case .pass: 1
        case .stop: 2
        }
    }

    init?(tableCode: UInt8) {
        guard let verdict = Self.allCases.first(where: { $0.tableCode == tableCode }) else { return nil }
        self = verdict
    }
}

extension FlowActor.AgentKind {
    var tableCode: UInt8 {
        switch self {
        case .agent: 1
        case .bot: 2
        }
    }

    init?(tableCode: UInt8) {
        guard let kind = Self.allCases.first(where: { $0.tableCode == tableCode }) else { return nil }
        self = kind
    }
}

extension Grant.Kind {
    var tableCode: UInt8 {
        switch self {
        case .session: 1
        case .untilTime: 2
        }
    }

    init?(tableCode: UInt8) {
        guard let kind = Self.allCases.first(where: { $0.tableCode == tableCode }) else { return nil }
        self = kind
    }
}

extension InternetAddress.Family {
    /// 4 for IPv4 and 6 for IPv6.
    var tableCode: UInt8 {
        switch self {
        case .ipv4: 4
        case .ipv6: 6
        }
    }

    init?(tableCode: UInt8) {
        guard let family = Self.allCases.first(where: { $0.tableCode == tableCode }) else { return nil }
        self = family
    }
}
