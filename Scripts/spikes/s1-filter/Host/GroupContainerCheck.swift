// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The question whether the system gives the host the container of the app group it shares with the filter, and whether
/// the container's path holds the team's prefix (question 21, AG-3).
///
/// Asking makes the container if it is not there, and on macOS 15 and later may make the system ask the person. So the
/// host asks only when a button says so (`HostModel.checkGroupContainer`), and never when it launches.
enum GroupContainerCheck {
    /// The group's name and the prefix its container's path should hold. Only names them: nothing is asked.
    struct Request: Sendable {
        let groupIdentifier: String
        let teamPrefix: String

        /// The request for a build that has a team and a signing identifier. The group is named as the entitlements
        /// name it, the team, a dot and the host's identifier. `nil` for a build with no team.
        init?(_ own: OwnSignature) {
            guard let team = own.team, PeerRequirement.isTeam(team), let identifier = own.identifier,
                  PeerRequirement.isIdentifier(identifier)
            else {
                return nil
            }
            groupIdentifier = team + "." + identifier
            teamPrefix = team + "."
        }
    }

    /// What the system answered. The container's path is not kept.
    struct Answer: Sendable {
        let available: Bool
        let hasTeamPrefix: Bool
    }

    /// Asks the system. Only the model's button method calls this.
    static func ask(_ request: Request) -> Answer {
        let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: request.groupIdentifier)
        return Answer(
            available: url != nil,
            hasTeamPrefix: url?.path(percentEncoded: false).contains(request.teamPrefix) ?? false
        )
    }
}
