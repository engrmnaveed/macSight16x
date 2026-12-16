// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Sentence {
    /// A program listens for connections (copy guide §3, Exposure; §2's words for listening).
    ///
    /// - 1×: "OpenClaw accepts connections from any device on your network." (the guide's example); "Postgres accepts
    ///   connections from this Mac only."; with a reach not known, "Postgres accepts connections." (proposals).
    /// - 4×: §2's "Open to network · port 8787" and "This Mac only · port 5432"; "Accepts connections · port 8787"
    ///   with a reach not known, and each without "· port" when the port is not known (proposals).
    /// - 16×: as at 4×. Proposal: §2's 16× column (`*:8787` TCP) needs a protocol and an address the input does not
    ///   carry.
    ///
    /// A reach that is not known is never read as this Mac only. A port starts at 4× (screen-spec's shared rule), and
    /// is written as its digits: it is a number that names, not a count, so it is never grouped ("8787", not "8,787").
    static func exposure(_ exposure: Exposure, depth: Depth, context: SentenceContext) -> Sentence {
        switch depth {
        case .glance:
            let actor = exposure.subject.actorPhrase(atStart: true, tool: nil, context: context)
            return Sentence(body: ExposureKey.sentence(exposure.reach).text(actor))
        case .detail, .inspect:
            let port = if case let .known(number) = exposure.port {
                String(number)
            } else {
                ""
            }
            return Sentence(body: ExposureKey.row(exposure.reach, portKnown: exposure.port.isKnown).text(port))
        }
    }
}

extension ExposureKey {
    /// The 1× sentence's words for a reach.
    static func sentence(_ reach: Observed<Exposure.Reach>) -> ExposureKey {
        switch reach {
        case .known(.anyDeviceOnYourNetwork): .anyDevice
        case .known(.thisMacOnly): .thisMacOnly
        case .unknown: .reachNotKnown
        }
    }

    /// The 4× row's words for a reach, with "· port" when the port is known.
    static func row(_ reach: Observed<Exposure.Reach>, portKnown: Bool) -> ExposureKey {
        switch (reach, portKnown) {
        case (.known(.anyDeviceOnYourNetwork), true): .openToNetworkOnPort
        case (.known(.thisMacOnly), true): .thisMacOnlyOnPort
        case (.unknown, true): .acceptsOnPort
        case (.known(.anyDeviceOnYourNetwork), false): .openToNetwork
        case (.known(.thisMacOnly), false): .thisMacOnlyRow
        case (.unknown, false): .accepts
        }
    }
}
