// SPDX-License-Identifier: Apache-2.0

import SightCore

/// How an attribution reaches the process it is about.
public enum AttributionLink: Sendable, Codable, Hashable {
    /// The process itself: it is the session's root, or its own program says who it is.
    case itself

    /// An ancestor this many parent links up, all read from the table.
    case ancestor(depth: Int)

    /// A session remembered from an earlier walk, where a link that is gone now was once read.
    case remembered

    /// The process the system holds responsible for this one, as the provider reported it.
    case responsibleProcess(ProcessKey)
}

extension AttributionLink {
    /// The same link seen from a child of the process it describes.
    var oneFurther: AttributionLink {
        switch self {
        case .itself: .ancestor(depth: 1)
        case let .ancestor(depth): .ancestor(depth: depth + 1)
        case .remembered, .responsibleProcess: self
        }
    }
}
