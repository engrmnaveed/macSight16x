// SPDX-License-Identifier: Apache-2.0

// One of the words every side of the product shares (docs/engineering/architecture.md §3). It is in SightCore, beside
// `ObservedString`, because the registry, the network code and the policy all name hosts, and the registry may
// import only SightCore.

/// A host name that passed the one rule the product reads host names by (destinations.md §2).
///
/// It is made only by checking text against the rule, in one of two forms: observed text a program or the network
/// gave (`init(_:)`, `init(observedBytes:)`), or text a person or a data file wrote (`init(written:)`,
/// `init(typed:)`). Text that breaks the rule is not a host name at all: it is never looked up, matched, repaired or
/// guessed at.
///
/// Its bytes are ASCII, lower case, with no final dot, and two names are equal when their bytes are. It is still
/// untrusted text: it is reached only through `untrusted` and `untrustedBytes`, and printing it gives a placeholder.
public struct HostName: Sendable, Hashable {
    /// The most bytes a host name may have once one final dot is dropped.
    public static let maximumBytes = 253

    /// The most bytes one label may have.
    public static let maximumLabelBytes = 63

    /// The most labels a host name can have. It follows from the two limits above: 127 one-byte labels and the 126
    /// dots between them are 253 bytes.
    public static let maximumLabels = 127

    /// The most labels of a name that a list the product decides by can hold: a scope, a rule, a grant and the
    /// knowledge base. A host may have more, and is then matched by the domains above it. It bounds what a decision
    /// looks up for each name of a flow (policy-engine §3.1, §8.6). Once released it may be raised and never lowered,
    /// since a list that was taken must stay one that is.
    public static let maximumListedLabels = 16

    /// The bytes compared: ASCII, lower case, no final dot.
    let bytes: [UInt8]

    /// Checks observed text by the observed rule and keeps it, or returns `nil` if it is not a host name. It is not
    /// one if:
    ///
    /// - it was cut;
    /// - it has a byte of 0x80 or above, so nothing is folded: not a Cyrillic letter, the dotless i, the Kelvin sign
    ///   or a full-width dot;
    /// - it is over 253 bytes once one final dot is dropped;
    /// - it has an empty label, or a label over 63 bytes;
    /// - it has a byte other than letters, digits, `-` and `_`, besides the dots between labels: a space, NUL, `:`,
    ///   `/`, `@`, `%`, `\`, `*` or `[`;
    /// - it reads as an address: its last label starts with a digit. That covers `203.0.113.7`, `0x7f000001`,
    ///   `1.2.3.0x4` and `1e1`.
    ///
    /// Otherwise its ASCII capitals are made lower case and one final dot is dropped; nothing else changes.
    public init?(_ observed: ObservedString) {
        guard !observed.isTruncated else { return nil }
        let text = observed.untrusted.utf8
        // A name and one final dot at most. Checked before the bytes are copied, so a long text costs nothing.
        guard text.count <= Self.maximumBytes + 1 else { return nil }
        var bytes = Array(text)
        guard HostNameRule.observed(&bytes) else { return nil }
        self.bytes = bytes
    }

    /// Checks bytes read from the network, such as a server name or a DNS name's labels joined by dots, by the
    /// observed rule, as `init(_:)` does, or returns `nil`. A parser bounds what it reads, so there is no cut to check.
    public init?(observedBytes text: Span<UInt8>) {
        guard text.count <= Self.maximumBytes + 1 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(text.count)
        for index in 0 ..< text.count {
            bytes.append(text[index])
        }
        guard HostNameRule.observed(&bytes) else { return nil }
        self.bytes = bytes
    }

    /// Whether bytes read from the network follow the observed rule, exactly when `init(observedBytes:)` would make a
    /// name of them, without making one or copying them: for a parser that only needs to know.
    public static func isObservedName(_ text: Span<UInt8>) -> Bool {
        guard text.count <= maximumBytes + 1 else { return false }
        guard !text.isEmpty, text[text.count - 1] == HostNameRule.dot else { return HostNameRule.isObserved(text) }
        return HostNameRule.isObserved(text.extracting(0 ..< text.count - 1))
    }

    /// Reads a name as a data file or stored policy holds it, by the written rule: lower-case labels of letters,
    /// digits and inner hyphens, 1 to 63 bytes each; at least two labels; at most 253 bytes; a last label that does
    /// not start with a digit. No capital, underscore, wildcard, port or final dot. Internationalized names are held
    /// only as their A-labels (`xn--…`): Unicode is refused, never converted. Throws the first rule the text breaks.
    public init(written text: String) throws(HostNameRefusal) {
        let bytes = Array(text.utf8)
        try HostNameRule.written(bytes)
        self.bytes = bytes
    }

    /// Reads a name a person typed: ASCII capitals are made lower case and one final dot is dropped, then the name
    /// must follow the written rule. Nothing else is changed; Unicode is refused, not converted.
    public init(typed text: String) throws(HostNameRefusal) {
        var bytes = text.utf8.map(HostNameRule.folded)
        if bytes.count > 1, bytes.last == HostNameRule.dot {
            bytes.removeLast()
        }
        try HostNameRule.written(bytes)
        self.bytes = bytes
    }

    /// Wraps bytes already known to follow the observed rule, such as the last labels of another host name.
    private init(checkedBytes: [UInt8]) {
        bytes = checkedBytes
    }

    /// The number of labels.
    public var labelCount: Int {
        bytes.count { $0 == HostNameRule.dot } + 1
    }

    /// Whether a list the product decides by can hold the name: it has at most `maximumListedLabels` labels. It reads
    /// no more of a longer name than shows that it is one.
    public var isListable: Bool {
        var labels = 1
        for byte in bytes where byte == HostNameRule.dot {
            labels += 1
            guard labels <= Self.maximumListedLabels else { return false }
        }
        return true
    }

    /// The name as text. Untrusted: it came from outside the product, so never build a command, a query, a path, a
    /// pattern or a prompt from it, and never log it in the clear.
    public var untrusted: String {
        // Every byte is ASCII, so each is one scalar.
        String(String.UnicodeScalarView(bytes.map { Unicode.Scalar($0) }))
    }

    /// The name's bytes: ASCII, lower case, no final dot. Untrusted, as `untrusted` is.
    public var untrustedBytes: [UInt8] {
        bytes
    }

    /// Whether the name is `domain` or a name under it: equal, or ending in a dot followed by `domain`, byte for
    /// byte. Walks from the end and allocates nothing.
    public func isWithin(_ domain: HostName) -> Bool {
        let name = bytes
        let suffix = domain.bytes
        guard name.count >= suffix.count else { return false }
        var nameIndex = name.count
        var suffixIndex = suffix.count
        while suffixIndex > 0 {
            nameIndex -= 1
            suffixIndex -= 1
            guard name[nameIndex] == suffix[suffixIndex] else { return false }
        }
        return nameIndex == 0 || name[nameIndex - 1] == HostNameRule.dot
    }

    /// The name made of its last `count` labels, such as `code.example` from `api.code.example` for 2, or `nil` unless
    /// `count` is 1 to `labelCount`. Only whole labels are taken, so the result is a host name too.
    public func lastLabels(_ count: Int) -> HostName? {
        guard count >= 1 else { return nil }
        var seen = 0
        var index = bytes.count
        while index > 0 {
            index -= 1
            if bytes[index] == HostNameRule.dot {
                seen += 1
                if seen == count {
                    return HostName(checkedBytes: Array(bytes[(index + 1)...]))
                }
            }
        }
        return seen + 1 == count ? self : nil
    }
}

extension HostName: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The name is never printed.
    public var description: String {
        "<host name>"
    }

    /// A fixed placeholder. The name is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a value does not print the name.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
