// SPDX-License-Identifier: Apache-2.0

/// Which card a day has (`NetworkList.Card`), without its rows. What the day's sources can cover decides it, so it is
/// known before the first read, and the skeleton stands in the columns of the card that comes (views.md §15.5).
public enum NetworkCardKind: Sendable, Hashable, CaseIterable {
    /// Category, Service, Used by, Data today, First seen and Status.
    case byPlace
    /// Used by, Address and Last seen.
    case byProgram
}

public extension NetworkList.Card {
    /// Which of the two it is.
    var kind: NetworkCardKind {
        switch self {
        case .byPlace: .byPlace
        case .byProgram: .byProgram
        }
    }
}
