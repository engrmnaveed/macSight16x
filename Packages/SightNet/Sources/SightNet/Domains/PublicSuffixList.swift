// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The public suffix list: which endings of a host name are open for anyone to register under, so that the
/// registrable domain of a host can be worked out (destinations.md §1 and §3).
///
/// Reading it never fails outright: a list that breaks any rule is kept as refused, and then every registrable
/// domain is `.notKnown`. Nothing is ever guessed from the last labels of a host.
public struct PublicSuffixList: Sendable {
    enum State: Sendable {
        case rules(SuffixIndex)
        case refused(PublicSuffixRefusal)
    }

    let state: State

    init(state: State) {
        self.state = state
    }

    /// Reads a list from bytes that need no digest check: a fixture made by a test, or bytes already checked.
    init(checkedBytes bytes: [UInt8]) {
        do {
            state = try .rules(SuffixIndex(SuffixListReader.read(bytes)))
        } catch {
            state = .refused(error)
        }
    }

    /// Reads the bundled list from its bytes and the SHA-256 digest of those same bytes, which the caller works out.
    ///
    /// The list is refused, before anything else is read, unless the digest is `bundledSHA256`. `SightNet` imports
    /// nothing that computes a digest, so the caller does: it reads the file and hashes the bytes it passes here.
    public init(bundled bytes: [UInt8], sha256: some Collection<UInt8>) {
        guard sha256.elementsEqual(Self.bundledSHA256) else {
            self.init(state: .refused(.digestMismatch))
            return
        }
        self.init(checkedBytes: bytes)
    }

    /// A list that could not be read at all: every registrable domain is `.notKnown`.
    public static let notRead = PublicSuffixList(state: .refused(.notRead))

    /// Why the list was refused, or `nil` if it is in use.
    public var refusal: PublicSuffixRefusal? {
        switch state {
        case .rules: nil
        case let .refused(refusal): refusal
        }
    }

    /// The number of rules in use: zero when the list was refused.
    public var ruleCount: Int {
        switch state {
        case let .rules(index): index.ruleCount
        case .refused: 0
        }
    }

    /// The registrable domain of a host under the rules of `sections`.
    public func registrableDomain(of host: HostName, in sections: PublicSuffixSections) -> RegistrableDomain {
        guard case let .rules(index) = state else { return .notKnown }
        // Step 7: "The registered or registrable domain is the public suffix plus one additional label."
        let labels = index.publicSuffixLabels(of: host, in: sections) + 1
        guard let domain = host.lastLabels(labels) else { return .none }
        return .domain(domain)
    }

    /// Whether the list has a public suffix beneath the name, under either section: a rule of the list is under it, or
    /// a wildcard rule is on it or under it. Worked out for every name when the list is loaded, so this is one lookup.
    ///
    /// A list that was refused or not read answers `.notKnown` for every name, never `.absent`. Two callers ask it: the
    /// knowledge base's reader, for a service's own domain, and the decision table's compiler, for a registrable domain
    /// that history would otherwise keep as a record covering every name under it (destinations.md §6.5).
    public func publicSuffix(beneath name: HostName) -> PublicSuffixBeneath {
        guard case let .rules(index) = state else { return .notKnown }
        return index.hasSuffixBeneath(name) ? .present : .absent
    }

    /// The host's public suffix under the rules of `sections`, or `nil` if the list was refused.
    func publicSuffix(of host: HostName, in sections: PublicSuffixSections) -> HostName? {
        guard case let .rules(index) = state else { return nil }
        return host.lastLabels(index.publicSuffixLabels(of: host, in: sections))
    }
}
