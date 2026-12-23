// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A domain or host name as policy holds it: a `HostName` in the written form, compared byte for byte.
///
/// Lower-case labels of letters, digits and inner hyphens, 1 to 63 bytes each; at least two labels; at most 253
/// bytes; a last label that does not start with a digit, so it cannot be read as the end of an address. No wildcard,
/// port, underscore or final dot. Internationalized names are held only as their A-labels (`xn--…`): Unicode is
/// refused, never converted. The rule is `HostName`'s, in `SightCore`; this type adds the policy's refusals and
/// prints its text.
///
/// It has at most 16 labels (`HostName.maximumListedLabels`), which is this type's own rule. A host may have more. No
/// entry or grant can then name it, and a domain above it covers it as it covers any other host.
///
/// It is made only by parsing: typed text, the knowledge base and the registry all go through `init(_:)` or
/// `init(typed:)`, and decoding does too.
public struct DomainName: Sendable, Hashable, Codable {
    /// The most bytes a name may have.
    public static let maximumBytes = HostName.maximumBytes

    /// The most bytes one label may have.
    public static let maximumLabelBytes = HostName.maximumLabelBytes

    /// The name, which passed the written form of the host-name rule.
    public let host: HostName

    /// The name as text.
    public var text: String {
        host.untrusted
    }

    /// Reads a name that must already be canonical: the form the knowledge base, the registry and stored policy use.
    public init(_ text: String) throws(ModelRefusal) {
        do {
            host = try HostName(written: text)
        } catch {
            throw ModelRefusal(error)
        }
        try checkLabelCount()
    }

    /// Reads a name a person typed: ASCII upper-case letters are made lower case and one final dot is dropped, then
    /// the name must be canonical. Nothing else is changed; Unicode is refused, not converted.
    public init(typed text: String) throws(ModelRefusal) {
        do {
            host = try HostName(typed: text)
        } catch {
            throw ModelRefusal(error)
        }
        try checkLabelCount()
    }

    /// Refuses a name of more labels than a decision reads of a flow's name: it would never be matched.
    private func checkLabelCount() throws(ModelRefusal) {
        guard host.isListable else { throw .nameHasTooManyLabels }
    }

    /// Decodes a name from its text, refusing text that is not canonical.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(container.decode(String.self))
    }

    /// Encodes the name as its text.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

extension DomainName: CustomStringConvertible {
    /// The name as text. Every byte has passed the parser.
    public var description: String {
        text
    }
}
