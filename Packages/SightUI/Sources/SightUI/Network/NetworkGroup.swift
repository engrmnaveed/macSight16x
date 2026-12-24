// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The group a destination's row belongs to: what the category column says on the group's first row, with its symbol
/// (B9: `.cat`). The groups are the knowledge base's categories, "Other services", "This Mac", "Browsers", "Not kept"
/// and "Unrecognized" (the lead's ruling on M2-13, views.md §15), and on a session's page "Not named yet" (§14.9).
///
/// `SightUI` holds the kind and draws the symbol; the words are given: the category's name comes from the copy guide's
/// list (§5, "Destination categories") through `SightExplain`, and this type decides none of them. Two rows are in the
/// same group when their kinds are the same; the title is carried for the words only.
public struct NetworkGroup: Sendable, Hashable {
    /// Which group, which picks the symbol.
    public enum Kind: Sendable, Hashable, CaseIterable {
        case modelProviders
        case codeHosting
        case packageRegistries
        case documentation
        case ownServices
        case messaging
        case analytics
        case contentDelivery
        /// Services the knowledge base names, of a kind this version has no name for.
        case otherServices
        /// Addresses of this Mac alone, a class of address and not a category (copy guide §5).
        case thisMac
        /// Browsers' connections, whose places Sight does not keep (the owner's ruling of 16 December 2026).
        case browsers
        /// The connections of programs that could not be told from a browser in time, whose places are not kept either.
        /// Nothing here says that one is a browser.
        case notKept
        /// Addresses whose names nothing can tell yet: Sight has not looked and failed, so it does not call them
        /// unrecognized. A session's page has it; the destinations card still has them under Unrecognized.
        case notNamed
        /// A destination the knowledge base does not name, shown by its host or address.
        case unrecognized

        /// The SF Symbol drawn beside the group's name, after the frames' drawings (B9: `svg.ic`, `.g.unk`). The
        /// frames draw stand-ins, so these are proposals for design (views.md §15.2); a name that is not a symbol
        /// draws nothing, which a test sees.
        public var symbol: String {
            switch self {
            case .modelProviders: "hexagon"
            case .codeHosting: "arrow.triangle.branch"
            case .packageRegistries: "shippingbox"
            case .documentation: "book"
            case .ownServices: "server.rack"
            case .messaging: "bubble.left"
            case .analytics: "chart.bar"
            case .contentDelivery: "photo.on.rectangle"
            case .otherServices: "square.grid.2x2"
            case .thisMac: "laptopcomputer"
            case .browsers: "globe"
            case .notKept: "eye.slash"
            case .notNamed: "number"
            case .unrecognized: "questionmark.circle.dashed"
            }
        }
    }

    /// Which group.
    public let kind: Kind

    /// The group's name as the category column says it: "Model providers", "This Mac", "Unrecognized".
    public let title: String

    /// Makes a group.
    public init(kind: Kind, title: String) {
        self.kind = kind
        self.title = title
    }
}
