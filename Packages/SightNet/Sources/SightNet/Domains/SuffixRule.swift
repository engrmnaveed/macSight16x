// SPDX-License-Identifier: Apache-2.0

/// One rule of the public suffix list, as the reader keeps it: encoded to ASCII, with its kind and its section.
struct SuffixRule: Sendable, Hashable {
    /// The three kinds of rule the format has (the Format page, "Entry Specification").
    enum Kind: Sendable, Hashable {
        /// A plain rule, such as `co.uk`: the name is a public suffix.
        case plain
        /// A wildcard rule, such as `*.ck`: every name one label under `name` is a public suffix.
        case wildcard
        /// An exception rule, such as `!www.ck`: the name is not a public suffix, though a wildcard covers it.
        case exception
    }

    /// The two sections of the list, as its comment markers divide it (the Format page, "Divisions").
    enum Section: Sendable, Hashable {
        /// Between `// ===BEGIN ICANN DOMAINS===` and `// ===END ICANN DOMAINS===`.
        case icannDomains
        /// Between `// ===BEGIN PRIVATE DOMAINS===` and `// ===END PRIVATE DOMAINS===`.
        case privateDomains
    }

    /// The rule's name in ASCII, lower case: for a wildcard, the part after `*.`; for an exception, the part after
    /// `!`.
    let name: [UInt8]

    let kind: Kind

    let section: Section
}
