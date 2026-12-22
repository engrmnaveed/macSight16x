// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A service the sample connections reach, as the destination knowledge base would name it.
///
/// A stand-in for the destination model of M2. Demo mode says which destination each connection reaches as
/// data (`DemoScenario.destination(of:)`), so no host name is matched here.
public struct DemoDestination: Sendable, Codable, Hashable, Identifiable {
    /// What kind of service it is, in the copy guide's categories.
    public enum Category: String, Sendable, Codable, Hashable, CaseIterable {
        /// A model provider, such as Anthropic.
        case modelProvider
        /// Code hosting, such as GitHub.
        case codeHosting
        /// A package registry, such as npm.
        case packageRegistry
        /// A service the person runs.
        case yourOwnService
        /// A service on this Mac, reached over loopback.
        case thisMacOnly
        /// Analytics and telemetry.
        case analytics
        /// Mail and messaging.
        case messaging
        /// An address the knowledge base does not know.
        case unrecognized
        /// A service the copy guide counts but does not name. Its name is its host, under a name reserved for
        /// examples, which no knowledge base lists.
        case unnamed
        /// The one destination that stands for every one that is not kept: where a browser connected (decision 98). It
        /// is no service, and nothing says how many places it stands for.
        case notKept
    }

    /// Identifies the destination.
    public let id: DestinationID

    /// The service's name, or `nil` for an address the knowledge base does not recognize and for what is not kept.
    public let service: String?

    /// What kind of service it is.
    public let category: Category

    /// Whether no app on the sample Mac had reached it before the sample day.
    public let isNewToday: Bool

    /// Makes a destination from its fixture data.
    public init(id: DestinationID, service: String?, category: Category, isNewToday: Bool) {
        self.id = id
        self.service = service
        self.category = category
        self.isNewToday = isNewToday
    }
}
