// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Reads the answer to one DNS question from a message Sight did not write.
///
/// Only a response to a standard query, with response code 0 and one question of class IN, is used. Only the
/// answer section is read: CNAME links are followed from the asked name, and A and AAAA records are taken when
/// their owner is the asked name or is reached from it through links in the same message. The authority and
/// additional sections, and anything after the answer section, are never read. Every limit is in
/// `NameSourceLimits`; reaching one stops the reading cleanly with a flag.
public enum DNSAnswerParser {
    /// RFC 1035 §3.2.2.
    static let typeA = 1
    /// RFC 1035 §3.2.2.
    static let typeCNAME = 5
    /// RFC 3596 §2.1.
    static let typeAAAA = 28
    /// RFC 1035 §3.2.4.
    static let classIN = 1

    /// Reads one DNS message, without TCP's two-byte length, and gives what it answers about the asked name.
    public static func parse(_ message: Span<UInt8>) -> DNSAnswerReading {
        do throws(DNSStop) {
            return try .answer(read(message))
        } catch {
            switch error {
            case let .notUsed(reason): return .notUsed(reason)
            case let .malformed(reason): return .malformed(reason)
            }
        }
    }

    /// The header fields the parser uses (RFC 1035 §4.1.1).
    private struct Header {
        var isTruncated: Bool
        var answerCount: Int
    }

    private static func read(_ message: Span<UInt8>) throws(DNSStop) -> DNSAnswer {
        guard message.count <= NameSourceLimits.dnsMessageBytes else { throw .malformed(.tooLarge) }
        var offset = 0
        let header = try readHeader(message, &offset)
        let asked = try readQuestion(message, &offset)
        var answers = DNSAnswerSection(isTruncated: header.isTruncated)
        try answers.read(message, &offset, count: header.answerCount)
        return try answers.answer(for: asked)
    }

    private static func readHeader(_ message: Span<UInt8>, _ offset: inout Int) throws(DNSStop) -> Header {
        guard message.count >= DNSName.headerBytes else { throw .malformed(.cutShort) }
        offset = 2
        let flags = try NameSourceWire.uint16(message, &offset, or: DNSStop.malformed(.cutShort))
        let questions = try NameSourceWire.uint16(message, &offset, or: DNSStop.malformed(.cutShort))
        let answers = try NameSourceWire.uint16(message, &offset, or: DNSStop.malformed(.cutShort))
        offset = DNSName.headerBytes
        // QR is the top bit, OPCODE the next four, TC the seventh, RCODE the last four.
        guard flags & 0x8000 != 0 else { throw .notUsed(.notAResponse) }
        guard (flags >> 11) & 0x0F == 0 else { throw .notUsed(.notAStandardQuery) }
        guard flags & 0x000F == 0 else { throw .notUsed(.errorResponse) }
        guard questions == 1 else { throw .notUsed(.notOneQuestion) }
        return Header(isTruncated: flags & 0x0200 != 0, answerCount: answers)
    }

    /// Reads the question (RFC 1035 §4.1.2) and gives the asked name.
    private static func readQuestion(_ message: Span<UInt8>, _ offset: inout Int) throws(DNSStop) -> DNSName {
        let name = try DNSName.read(message, at: &offset, end: message.count, pastEnd: .cutShort)
        try NameSourceWire.skip(2, message, &offset, or: DNSStop.malformed(.cutShort))
        let questionClass = try NameSourceWire.uint16(message, &offset, or: DNSStop.malformed(.cutShort))
        guard questionClass == classIN else { throw .notUsed(.notClassIN) }
        guard name.isUsable else { throw .notUsed(.askedNameUnusable) }
        return name
    }
}

/// One A, AAAA or CNAME record of class IN from the answer section.
private struct DNSRecord {
    enum Content {
        case address(InternetAddress)
        case alias(DNSName)
    }

    var owner: DNSName
    var content: Content
    /// The time to live, with a value whose top bit is set counted as 0 (RFC 2181 §8).
    var timeToLive: UInt32
}

/// The records of the answer section that matter, and what was counted while reading them.
private struct DNSAnswerSection {
    let isTruncated: Bool
    var records: [DNSRecord] = []
    var examined = 0
    var unusableNames = 0
    var limits: Set<DNSAnswerLimit> = []

    /// Reads up to `count` records, at most `NameSourceLimits.dnsRecordsExamined`. With the truncation bit set, a
    /// cut stops the reading and keeps the records that arrived whole.
    mutating func read(_ message: Span<UInt8>, _ offset: inout Int, count: Int) throws(DNSStop) {
        while examined < min(count, NameSourceLimits.dnsRecordsExamined) {
            do throws(DNSStop) {
                let record = try Self.readRecord(message, &offset)
                examined += 1
                if let record {
                    unusableNames += record.owner.isUsable ? 0 : 1
                    if case let .alias(target) = record.content, !target.isUsable {
                        unusableNames += 1
                    }
                    records.append(record)
                }
            } catch {
                guard isTruncated, error == .malformed(.cutShort) else { throw error }
                return
            }
        }
        if count > examined {
            limits.insert(.records)
        }
    }

    /// Reads one resource record (RFC 1035 §4.1.3). Gives `nil` for a record that is not an A, AAAA or CNAME of
    /// class IN, after checking its owner name and skipping its data by its stated length.
    private static func readRecord(_ message: Span<UInt8>, _ offset: inout Int) throws(DNSStop) -> DNSRecord? {
        let cut = DNSStop.malformed(.cutShort)
        let owner = try DNSName.read(message, at: &offset, end: message.count, pastEnd: .cutShort)
        let type = try NameSourceWire.uint16(message, &offset, or: cut)
        let recordClass = try NameSourceWire.uint16(message, &offset, or: cut)
        let statedLife = try NameSourceWire.uint32(message, &offset, or: cut)
        let dataLength = try NameSourceWire.uint16(message, &offset, or: cut)
        let dataRange = try NameSourceWire.range(dataLength, message, &offset, or: cut)
        let data = message.extracting(dataRange)
        let life = statedLife & 0x8000_0000 == 0 ? statedLife : 0
        guard recordClass == DNSAnswerParser.classIN else { return nil }
        switch type {
        case DNSAnswerParser.typeA, DNSAnswerParser.typeAAAA:
            // An A record's data is four bytes (RFC 1035 §3.4.1), an AAAA record's sixteen (RFC 3596 §2.2).
            guard data.count == (type == DNSAnswerParser.typeA ? 4 : 16) else { throw .malformed(.addressLength) }
            var octets: [UInt8] = []
            for index in 0 ..< data.count {
                octets.append(data[index])
            }
            guard let address = InternetAddress(octets: octets) else { throw .malformed(.addressLength) }
            return DNSRecord(owner: owner, content: .address(address), timeToLive: life)
        case DNSAnswerParser.typeCNAME:
            // The data is one name, which may be compressed and must fill it exactly (RFC 1035 §3.3.1, §4.1.4).
            var nameEnd = dataRange.lowerBound
            let target = try DNSName.read(message, at: &nameEnd, end: offset, pastEnd: .aliasLength)
            guard nameEnd == offset else { throw .malformed(.aliasLength) }
            return DNSRecord(owner: owner, content: .alias(target), timeToLive: life)
        default:
            return nil
        }
    }

    /// The answer for the asked name: the CNAME chain from it, and the addresses at the names in the chain.
    func answer(for asked: DNSName) throws(DNSStop) -> DNSAnswer {
        var chain = DNSAliasChain(asked: asked)
        var limits = limits
        var used = try chain.follow(records, limits: &limits)
        var addresses: [DNSAnswer.Address] = []
        for record in records {
            guard case let .address(address) = record.content, let reach = chain.lifetime(reaching: record.owner) else {
                continue
            }
            used += 1
            let life = min(record.timeToLive, reach)
            if let index = addresses.firstIndex(where: { $0.address == address }) {
                addresses[index].timeToLive = min(addresses[index].timeToLive, life)
            } else if addresses.count < NameSourceLimits.dnsAddresses {
                addresses.append(DNSAnswer.Address(address: address, timeToLive: life))
            } else {
                limits.insert(.addresses)
            }
        }
        return DNSAnswer(
            askedName: ObservedString(asked.text),
            addresses: addresses,
            aliasLinks: chain.links,
            recordsExamined: examined,
            recordsSkipped: examined - used,
            unusableNames: unusableNames,
            isTruncated: isTruncated,
            limitsReached: limits
        )
    }
}

/// The names reached from the asked name through CNAME links, each with the smallest time to live on the way.
private struct DNSAliasChain {
    private var names: [DNSName]
    private var lifetimes: [UInt32]

    init(asked: DNSName) {
        names = [asked]
        lifetimes = [.max]
    }

    var links: Int {
        names.count - 1
    }

    /// The smallest time to live of the links that reach `name`, if the chain reaches it.
    func lifetime(reaching name: DNSName) -> UInt32? {
        guard name.isUsable, let index = names.firstIndex(of: name) else { return nil }
        return lifetimes[index]
    }

    /// Follows links from the last name reached, at most `NameSourceLimits.dnsAliasLinks`, and gives how many
    /// CNAME records were used. One name may have only one target (RFC 2181 §10.1); the same record twice is one
    /// link. A target that breaks the name rule ends the chain, and one already in it is a loop.
    mutating func follow(_ records: [DNSRecord], limits: inout Set<DNSAnswerLimit>) throws(DNSStop) -> Int {
        var used = 0
        while let current = names.last {
            var target: DNSName?
            var life = UInt32.max
            for record in records {
                guard case let .alias(next) = record.content, record.owner.isUsable, record.owner == current else {
                    continue
                }
                guard target == nil || target == next else { throw .malformed(.conflictingAliases) }
                target = next
                life = min(life, record.timeToLive)
                used += 1
            }
            guard let target, target.isUsable else { break }
            guard !names.contains(target) else { throw .malformed(.aliasLoop) }
            guard links < NameSourceLimits.dnsAliasLinks else {
                limits.insert(.aliasLinks)
                break
            }
            names.append(target)
            lifetimes.append(min(lifetimes.last ?? .max, life))
        }
        return used
    }
}
