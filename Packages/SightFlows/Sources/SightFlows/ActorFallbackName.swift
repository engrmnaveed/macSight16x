// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The name an actor reads by when no registry entry names it: an app's bundle folder without `.app`, or a program's
/// file name, as observed. Untrusted, and never an identity: anyone can name a folder like an app.
///
/// A registry agent is named from the registry when it is read, and macOS and an actor nothing is known about have no
/// observed name, so only an app or a program has one.
public struct ActorFallbackName: Sendable, Hashable {
    /// The name as observed. Untrusted.
    public let text: ObservedString

    /// Whether the path it was taken from was cut, so that the name may be cut too.
    public let isTruncated: Bool

    /// Wraps a stored name and its mark.
    public init(text: ObservedString, isTruncated: Bool) {
        self.text = text
        self.isTruncated = isTruncated
    }

    /// The name an attribution gives its actor, or `nil` when it gives none: a registry agent, macOS, not known, or a
    /// path that ends in a slash.
    public static func of(_ actor: AttributedActor) -> ActorFallbackName? {
        switch actor {
        case let .app(bundlePath): name(in: bundlePath, droppingApp: true)
        case let .program(path): name(in: path, droppingApp: false)
        case .session, .system, .notKnown: nil
        }
    }

    /// The last component of a path, cut at the byte `/` (never inside a character), without a final `.app` in any
    /// letter case when `droppingApp` and something comes before it.
    private static func name(in path: ObservedString, droppingApp: Bool) -> ActorFallbackName? {
        let text = path.untrusted
        let utf8 = text.utf8
        let start = utf8.lastIndex(of: UInt8(ascii: "/")).map { utf8.index(after: $0) } ?? utf8.startIndex
        var end = utf8.endIndex
        if droppingApp, utf8.distance(from: start, to: end) > 4 {
            let extensionStart = utf8.index(end, offsetBy: -4)
            if utf8[extensionStart...].map(lowercased).elementsEqual(Array(".app".utf8)) {
                end = extensionStart
            }
        }
        guard start < end else { return nil }
        return ActorFallbackName(text: ObservedString(String(text[start ..< end])), isTruncated: path.isTruncated)
    }

    /// An ASCII capital made lower case, and every other byte as it is.
    private static func lowercased(_ byte: UInt8) -> UInt8 {
        (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains(byte) ? byte | 0x20 : byte
    }
}

extension ActorFallbackName: RedactedPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<actor name>"
}
