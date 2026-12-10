// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What one DNS response says about the name a program asked for: the addresses it gives for that name, with the
/// time each may be used for.
public struct DNSAnswer: Sendable, Codable, Hashable {
    /// One address the answer gives for the asked name.
    public struct Address: Sendable, Codable, Hashable {
        /// The address, from an A or AAAA record.
        public var address: InternetAddress

        /// How long the answer holds, in seconds: the smallest time to live of the record and of the CNAME links
        /// that lead to it. A value with its top bit set counts as 0 (RFC 2181 §8).
        public var timeToLive: UInt32

        /// Makes an address with its time to live.
        public init(address: InternetAddress, timeToLive: UInt32) {
            self.address = address
            self.timeToLive = timeToLive
        }
    }

    /// The name in the question, in lowercase ASCII without a final dot. It followed the observed host-name rule
    /// (`HostName`) when this answer was made; a consumer makes a `HostName` from it, which checks it again, so an
    /// answer that was decoded or crossed a process boundary is checked where it is used. Untrusted.
    public var askedName: ObservedString

    /// The distinct addresses given for the asked name, directly or through CNAME links, in the message's order.
    public var addresses: [Address]

    /// How many CNAME links were followed from the asked name.
    public var aliasLinks: Int

    /// How many answer records were read.
    public var recordsExamined: Int

    /// How many of those were not an A, AAAA or CNAME record of class IN reached from the asked name.
    public var recordsSkipped: Int

    /// How many names in A, AAAA or CNAME records of class IN broke the host-name rule and so could not be used.
    public var unusableNames: Int

    /// Whether the server marked the message as truncated. Only the records that arrived whole are used.
    public var isTruncated: Bool

    /// The limits that stopped the reading early, if any.
    public var limitsReached: Set<DNSAnswerLimit>

    /// Makes an answer from its parts.
    public init(
        askedName: ObservedString,
        addresses: [Address],
        aliasLinks: Int,
        recordsExamined: Int,
        recordsSkipped: Int,
        unusableNames: Int,
        isTruncated: Bool,
        limitsReached: Set<DNSAnswerLimit>
    ) {
        self.askedName = askedName
        self.addresses = addresses
        self.aliasLinks = aliasLinks
        self.recordsExamined = recordsExamined
        self.recordsSkipped = recordsSkipped
        self.unusableNames = unusableNames
        self.isTruncated = isTruncated
        self.limitsReached = limitsReached
    }
}

/// A limit that stopped the reading of an answer early (`NameSourceLimits`).
public enum DNSAnswerLimit: String, Sendable, Codable, Hashable, CaseIterable {
    /// The message held more answer records than are examined.
    case records
    /// The CNAME chain was longer than is followed.
    case aliasLinks
    /// The message gave more addresses for the name than are kept.
    case addresses
}
