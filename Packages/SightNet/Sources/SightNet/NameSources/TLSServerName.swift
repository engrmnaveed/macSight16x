// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The server name in a ClientHello, and whether it names where the connection goes.
///
/// The text is in lowercase ASCII, with its final dot kept if the program sent one. Untrusted.
public enum TLSServerName: Sendable, Codable, Hashable {
    /// The hello carries no Encrypted Client Hello, so the name is the one the program asked to reach.
    case destination(ObservedString)

    /// The hello carries an Encrypted Client Hello, so this is the public cover name in the outer hello (RFC 9849
    /// §6.1), not the destination. A client that sends the extension only as GREASE (RFC 9849 §6.2) leaves its real
    /// name here instead, and the two are built to look alike (§10.10.4), so this name is never taken as the
    /// destination.
    case coverName(ObservedString)

    /// The name, if it is the destination.
    public var destination: ObservedString? {
        switch self {
        case let .destination(name): name
        case .coverName: nil
        }
    }

    /// The text as sent, whichever kind of name it is.
    public var name: ObservedString {
        switch self {
        case let .destination(name), let .coverName(name): name
        }
    }
}
