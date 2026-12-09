// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words vitals views show and VoiceOver reads, in US English, the base localization. Patterns are in
/// `docs/design/copy-guide.md`; the states of a value are in its §5.
enum VitalsText {
    // MARK: Labels

    static let cpu = String(localized: "CPU", bundle: .module, comment: "Label of the CPU tile in the vitals strip.")
    static let memory = String(
        localized: "Memory",
        bundle: .module,
        comment: "Label of the memory tile in the vitals strip."
    )
    static let network = String(
        localized: "Network",
        bundle: .module,
        comment: "Label of the network tile in the vitals strip."
    )
    static let battery = String(
        localized: "Battery",
        bundle: .module,
        comment: "Label of the battery tile in the vitals strip."
    )
    static let diskFree = String(
        localized: "Disk free",
        bundle: .module,
        comment: "Label of the tile that shows free disk space, in place of the battery on a Mac without one."
    )
    static let received = String(
        localized: "Received",
        bundle: .module,
        comment: "VoiceOver: the network data coming in, before its rate."
    )
    static let sent = String(
        localized: "Sent",
        bundle: .module,
        comment: "VoiceOver: the network data going out, before its rate."
    )

    // MARK: States of a value

    static let notReadYetSpoken = String(
        localized: "not read yet",
        bundle: .module,
        comment: "VoiceOver: a vital that has not been read since the app started."
    )
    static let unavailableShown = String(
        localized: "Unavailable",
        bundle: .module,
        comment: "Shown in place of a vital this Mac cannot report."
    )
    /// What VoiceOver says for an unavailable vital: only the cause the source gave, or none.
    static func unavailableSpoken(_ reason: VitalUnavailableReason?) -> String {
        switch reason {
        case nil:
            String(localized: "not available", bundle: .module, comment: "VoiceOver: a vital that cannot be read.")
        case .notOnThisMac:
            String(
                localized: "not available on this Mac",
                bundle: .module,
                comment: "VoiceOver: a vital this Mac has no hardware for, such as a battery on a desktop."
            )
        case .needsMoreAccess:
            String(
                localized: "not available without more access",
                bundle: .module,
                comment: "VoiceOver: a vital Sight needs more access to read."
            )
        case .notSupportedBySystem:
            String(
                localized: "not available on this version of macOS",
                bundle: .module,
                comment: "VoiceOver: a vital this version of macOS does not offer."
            )
        }
    }

    /// The help tag of an unavailable vital, when the source gave a cause.
    static func unavailableHelp(_ reason: VitalUnavailableReason) -> String {
        switch reason {
        case .notOnThisMac:
            String(
                localized: "Not available on this Mac.",
                bundle: .module,
                comment: "Help tag: a vital this Mac has no hardware for."
            )
        case .needsMoreAccess:
            String(
                localized: "Not available without more access.",
                bundle: .module,
                comment: "Help tag: a vital Sight needs more access to read."
            )
        case .notSupportedBySystem:
            String(
                localized: "Not available on this version of macOS.",
                bundle: .module,
                comment: "Help tag: a vital this version of macOS does not offer."
            )
        }
    }

    static let noReadingShown = String(
        localized: "No reading",
        bundle: .module,
        comment: "Shown in place of a vital whose last read failed or is late."
    )
    static let noReadingSpoken = String(
        localized: "no reading right now",
        bundle: .module,
        comment: "VoiceOver: a vital whose last read failed or is late."
    )
    static let invalidSpoken = String(
        localized: "no valid reading",
        bundle: .module,
        comment: "VoiceOver: a vital whose reading cannot be right (shown as an em dash)."
    )

    // MARK: Trend

    static func trend(_ trend: VitalTrend) -> String {
        switch trend {
        case .rising:
            String(localized: "rising", bundle: .module, comment: "VoiceOver: a vital went up over the last minute.")
        case .falling:
            String(
                localized: "falling",
                bundle: .module,
                comment: "VoiceOver: a vital went down over the last minute."
            )
        case .steady:
            String(
                localized: "steady",
                bundle: .module,
                comment: "VoiceOver: a vital stayed about the same over the last minute."
            )
        case .notEnoughReadings:
            String(
                localized: "no trend yet",
                bundle: .module,
                comment: "VoiceOver: too few readings in the last minute to say which way a vital moved."
            )
        }
    }

    // MARK: Joining

    /// Parts read with a short pause between them: "23%, steady".
    static func listing(_ parts: [String]) -> String {
        parts.joined(separator: ", ")
    }

    /// Phrases read as sentences: "Received, 4.2 megabytes per second, rising. Sent, …".
    static func sentences(_ phrases: [String]) -> String {
        phrases.map { $0 + "." }.joined(separator: " ")
    }
}
