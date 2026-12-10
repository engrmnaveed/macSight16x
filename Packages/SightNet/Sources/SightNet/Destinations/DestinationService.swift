// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One service the knowledge base knows, as its file states it once every rule of the schema holds.
///
/// There is no way to make one except reading a knowledge base file (`DestinationKnowledgeBase`), so every service has
/// passed those rules. For the same reason it is not `Codable`. Its texts came from the file, which was reviewed and
/// signed, but are still kept as `ObservedString` so that none can be put into a command, a path or a log by accident.
/// The sources the file cites are for reviewers only: they are checked and then dropped, so the app can never open,
/// show or log them.
public struct DestinationService: Sendable, Hashable {
    /// The service's key, unique in the file.
    public let key: DestinationServiceKey

    /// The service's name, as people see it, such as "Example Code Host". No two services' names look the same.
    public let name: ObservedString

    /// Who runs the service, as people see it.
    public let owner: ObservedString

    /// What kind of service it is.
    public let category: DestinationCategory

    /// One line saying what the service is: the file's `description`. It describes the service, never an actor.
    public let summary: ObservedString

    /// The domains the service runs on. Each covers itself and every name under it. None is a public suffix or has
    /// one beneath it, and none is under another of the same service.
    public let domains: [HostName]

    /// Names under which many customers' content is served, such as one company's ending for its customers' pages. A
    /// match through one of these names the service only as the host's provider (`DestinationMatch.isShared`).
    public let sharedDomains: [HostName]
}
