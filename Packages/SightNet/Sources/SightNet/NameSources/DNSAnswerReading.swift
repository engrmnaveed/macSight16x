// SPDX-License-Identifier: Apache-2.0

/// What reading one DNS message gave.
public enum DNSAnswerReading: Sendable, Codable, Hashable {
    /// The message answers a question about one name.
    case answer(DNSAnswer)
    /// The message is well formed as far as it was read, but is not an answer Sight uses.
    case notUsed(DNSUnusedReason)
    /// The message breaks the format, so nothing in it is used.
    case malformed(DNSMalformation)
}

/// Why a DNS message is not an answer Sight uses. None of these is an error.
public enum DNSUnusedReason: String, Sendable, Codable, Hashable, CaseIterable {
    /// It is a query, not a response.
    case notAResponse
    /// It is not a standard query (its opcode is not 0).
    case notAStandardQuery
    /// The server answered with an error code.
    case errorResponse
    /// It does not ask exactly one question.
    case notOneQuestion
    /// Its question is not of class IN.
    case notClassIN
    /// The asked name breaks the host-name rule, a last label that starts with a digit included, or is the root.
    case askedNameUnusable
}

/// How a DNS message breaks the format. Each is fixed and carries nothing from the message.
public enum DNSMalformation: String, Sendable, Codable, Hashable, CaseIterable {
    /// It is larger than any one DNS message can be.
    case tooLarge
    /// It ends inside its header, its question or, with the truncation bit clear, its answer section.
    case cutShort
    /// A length byte uses one of the two label types reserved by RFC 1035 §4.1.4.
    case reservedLabelType
    /// A name is longer than 255 bytes on the wire.
    case nameTooLong
    /// A compression pointer does not lead to labels that lie wholly before the labels it ends.
    case pointerNotBackward
    /// A compression pointer points into the twelve-byte header.
    case pointerIntoHeader
    /// One name follows more compression pointers than `NameSourceLimits.dnsPointerJumps`.
    case tooManyPointerJumps
    /// An A record's data is not four bytes, or an AAAA record's is not sixteen.
    case addressLength
    /// A CNAME record's name does not fill its data exactly.
    case aliasLength
    /// One name has two CNAME records with different targets (RFC 2181 §10.1).
    case conflictingAliases
    /// The CNAME chain from the asked name comes back to a name already in it.
    case aliasLoop
}
