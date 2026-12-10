// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsCore
@testable import SightCore
@testable import SightNet
@testable import SightPolicy
import Testing

/// The host-name rule and "this Mac", held to every answer the old copies gave (`FrozenNameRules`,
/// `FrozenAddressRules`), on the structured inputs and on seeded random text.
///
/// Each random input is made from its own seed, the first seed plus its place in the run, so a failure names the one
/// seed that makes it. `SIGHT_FUZZ_SEED` sets the first seed and `SIGHT_FUZZ_COUNT` the number of random inputs.
@Suite("One host name: the single rule against the old copies")
struct OneHostNameDifferentialTests {
    static let inputs = NameRuleInputs.all(NameRuleInputs.Run())

    @Test func `observed text is a host name exactly when both old observed rules said so, in the same bytes`() {
        var problems = Problems()
        var accepted = 0
        for input in Self.inputs {
            let observed = ObservedString(text(input.bytes))
            let old = FrozenHostName.observe(observed)
            let oldPolicy = FrozenObservedName.observe(observed)
            let name = HostName(observed)
            accepted += old == nil ? 0 : 1
            if old != oldPolicy || name?.bytes != old {
                problems.add(
                    input,
                    "old \(describe(old)), old policy \(describe(oldPolicy)), new \(describe(name?.bytes))"
                )
            }
            // B5: the policy printed an observed name as `<observed name>`; every host name now prints as one.
            if let name, "\(name)" != "<host name>" || FrozenObservedName.placeholder != "<observed name>" {
                problems.add(input, "printed as something other than the placeholder")
            }
        }
        #expect(problems.isEmpty, "\(problems)")
        #expect(accepted > 1000)
    }

    @Test func `an observed name is within a domain exactly when the old matching said so`() {
        var problems = Problems()
        let domains = ["code.example", "x.example", "a.b", "b.c", "xn--a.b", "a-b.example"].map { Array($0.utf8) }
        let observed = ["code.example", "api.code.example", "a.b", "x.a.b", "_x.a.b", "evilcode.example", "b"]
            .map { Array($0.utf8) }
        for input in Self.inputs {
            let asObserved = FrozenObservedName.observe(ObservedString(text(input.bytes)))
            let asDomain = try? FrozenDomainName.parse(text(input.bytes)).get()
            let pairs = (asObserved.map { name in domains.map { (name, $0) } } ?? [])
                + (asDomain.map { domain in observed.map { ($0, domain) } } ?? [])
            for (name, domain) in pairs {
                guard let newName = HostName(ObservedString(text(name))), let newDomain = try? DomainName(text(domain))
                else {
                    problems.add(input, "a name or a domain the old rules read is no longer read")
                    continue
                }
                let pattern = DestinationPattern.domain(newDomain)
                let flow = FlowDestination(
                    names: [ObservedHostName(name: ObservedString(text(name)), source: .flow)],
                    remote: .unknown(.notReported),
                    direction: .known(.outbound)
                )
                let matched = pattern.match(flow, effect: .loosens) != nil
                if newName.isWithin(newDomain.host) != FrozenObservedName.isWithin(name, domain)
                    || matched != FrozenObservedName.isWithin(name, domain)
                {
                    problems.add(input, "\(describe(name)) within \(describe(domain)) changed")
                }
            }
        }
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test func `a written or typed name is read exactly as the old domain-name parser read it, refusal included`() {
        var problems = Problems()
        for input in Self.inputs {
            let written = text(input.bytes)
            let old = FrozenDomainName.parse(written)
            let new = Result { () throws(ModelRefusal) in try DomainName(written).host.bytes }
            let oldTyped = FrozenDomainName.typed(written)
            let newTyped = Result { () throws(ModelRefusal) in try DomainName(typed: written).host.bytes }
            let core = Result { () throws(HostNameRefusal) in try HostName(written: written).bytes }
            let coreTyped = Result { () throws(HostNameRefusal) in try HostName(typed: written).bytes }
            if new != old || newTyped != oldTyped || core.mapError(Self.modelRefusal) != old
                || coreTyped.mapError(Self.modelRefusal) != oldTyped
            {
                problems.add(
                    input,
                    "old \(old) and \(oldTyped), new \(new) and \(newTyped), core \(core) and \(coreTyped)"
                )
            }
        }
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test func `a model host reads exactly as the registry's old rule read it`() {
        var problems = Problems()
        for input in Self.inputs {
            let written = text(input.bytes)
            let old = FrozenRegistryText.isHost(written)
            let new = RegistryText.isHost(written)
            let isWritten = (try? HostName(written: written)) != nil
            if new != old || isWritten != old {
                problems.add(input, "old \(old), new \(new), written form \(isWritten)")
            }
        }
        #expect(problems.isEmpty, "\(problems)")
    }

    /// A server name is given as the old rule gave it, with two changes and no others. B1: a name the old rule gave
    /// whose last label starts with a digit (`192.0.2.1`) is now unusable, so none is given and the unusable flag is
    /// set. B2: a name the old rule gave with its final dot is now given without it.
    @Test func `a server name is given as the old rule gave it, but for B1 and B2`() {
        var problems = Problems()
        var changed = (addressLike: 0, finalDot: 0)
        for input in Self.inputs where !input.bytes.isEmpty {
            let reading = TLSClientHelloParser.parse(NameWireMessages.hello(serverName: input.bytes).span)
            guard case let .clientHello(summary) = reading else {
                problems.add(input, "not read: \(reading)")
                continue
            }
            let old = FrozenNameSourceText.hostName(input.bytes)
            var expected = old
            if let name = old, name.last == FrozenBytes.dot {
                expected = Array(name.dropLast())
                changed.finalDot += 1
            }
            if let name = expected, Self.lastLabelStartsWithDigit(name) {
                expected = nil
                changed.addressLike += 1
            }
            let given = summary.serverName.map { Array($0.untrusted.utf8) }
            if given != expected || summary.hasUnusableServerName != (expected == nil) {
                problems.add(
                    input,
                    "old \(describe(old)), expected \(describe(expected)), new \(describe(given)), unusable flag "
                        + "\(summary.hasUnusableServerName)"
                )
            }
        }
        #expect(problems.isEmpty, "\(problems)")
        #expect(changed.addressLike > 1000 && changed.finalDot > 1000, "\(changed)")
    }

    /// The DNS answer parser uses names as the old rule did, with two changes and no others. B3: an asked name the
    /// old rule used whose last label starts with a digit is now unusable, so the answer is not used. B4: an alias
    /// target the old rule followed whose last label starts with a digit now ends the chain, and it and the owner of
    /// the record that gives its address are counted as unusable names.
    @Test func `an asked name and an alias target are used as the old rule used them, but for B3 and B4`() {
        var problems = Problems()
        var changed = (asked: 0, alias: 0)
        for input in Self.inputs {
            guard let labels = NameWireMessages.labels(input.bytes) else { continue }
            let addressLike = Self.lastLabelStartsWithDigit(labels.last ?? [])
            let asked = DNSAnswerParser.parse(NameWireMessages.dnsAsking(labels).span)
            let oldAsked = Self.oldAsked(labels, usable: FrozenNameSourceText.isUsableDNSName(labels))
            var expectedAsked = oldAsked
            if case .answer = oldAsked, addressLike {
                expectedAsked = .notUsed(.askedNameUnusable)
                changed.asked += 1
            }
            if asked != expectedAsked {
                problems.add(input, "asked: old \(oldAsked), expected \(expectedAsked), new \(asked)")
            }
            let alias = DNSAnswerParser.parse(NameWireMessages.dnsAlias(to: labels).span)
            let oldAlias = Self.oldAlias(labels, usable: FrozenNameSourceText.isUsableDNSName(labels))
            var expectedAlias = oldAlias
            if case let .answer(answer) = oldAlias, answer.aliasLinks == 1, addressLike {
                expectedAlias = Self.oldAlias(labels, usable: false)
                changed.alias += 1
            }
            if alias != expectedAlias {
                problems.add(input, "alias: old \(oldAlias), expected \(expectedAlias), new \(alias)")
            }
        }
        #expect(problems.isEmpty, "\(problems)")
        #expect(changed.asked > 1000 && changed.alias > 1000, "\(changed)")
    }

    @Test func `this Mac and the address classes answer as before on every address tried`() {
        var problems: [String] = []
        var checked = 0
        for address in AddressSample.all {
            checked += 1
            let old = FrozenAddressClass(address)
            let new: FrozenAddressClass = switch address.addressClass {
            case .thisMacOnly: .thisMacOnly
            case .unspecified: .unspecified
            case .other: .other
            }
            let destination = AddressRange.thisMac(.outbound).contains { $0.contains(address) }
            let source = AddressRange.thisMac(.inbound).contains { $0.contains(address) }
            if new != old || destination != FrozenThisMac.isThisMacAsDestination(address)
                || source != FrozenThisMac.isThisMacAsSource(address),
               problems.count < 5
            {
                problems.append("\(address.octets): class \(old) became \(new), destination \(destination)")
            }
        }
        #expect(problems.isEmpty, "\(problems)")
        #expect(checked > 100_000)
    }

    /// The policy's refusal for each of the rule's, written out here rather than taken from the code.
    static func modelRefusal(_ refusal: HostNameRefusal) -> ModelRefusal {
        switch refusal {
        case .empty: .nameEmpty
        case .notASCII: .nameNotASCII
        case .tooLong: .nameTooLong
        case .endsWithDot: .nameEndsWithDot
        case .labelEmpty: .labelEmpty
        case .labelTooLong: .labelTooLong
        case .byteNotAllowed: .nameByteNotAllowed
        case .labelHyphenAtEdge: .labelHyphenAtEdge
        case .oneLabel: .nameHasOneLabel
        case .lastLabelStartsWithDigit: .lastLabelStartsWithDigit
        }
    }

    /// Whether a name's last label (or a label) starts with a digit: the one rule the parsers did not apply before.
    static func lastLabelStartsWithDigit(_ name: [UInt8]) -> Bool {
        let last = name.split(separator: FrozenBytes.dot, omittingEmptySubsequences: false).last ?? []
        return last.first.map(FrozenBytes.isDigit) ?? false
    }

    // MARK: What the old DNS rule gave

    /// The reading of `NameWireMessages.dnsAsking(labels)` under the old rule, where `usable` is what it said of the
    /// name.
    static func oldAsked(_ labels: [[UInt8]], usable: Bool) -> DNSAnswerReading {
        guard NameWireMessages.wire(labels).count <= 255 else { return .malformed(.nameTooLong) }
        guard usable else { return .notUsed(.askedNameUnusable) }
        return .answer(DNSAnswer(
            askedName: ObservedString(dotted(labels)),
            addresses: [DNSAnswer.Address(address: NameWireMessages.address, timeToLive: 3600)],
            aliasLinks: 0,
            recordsExamined: 1,
            recordsSkipped: 0,
            unusableNames: 0,
            isTruncated: false,
            limitsReached: []
        ))
    }

    /// The reading of `NameWireMessages.dnsAlias(to: labels)` under the old rule, where `usable` is what it said of
    /// the target.
    static func oldAlias(_ labels: [[UInt8]], usable: Bool) -> DNSAnswerReading {
        guard NameWireMessages.wire(labels).count <= 255 else { return .malformed(.nameTooLong) }
        if usable, dotted(labels) == "start.example" {
            return .malformed(.aliasLoop)
        }
        return .answer(DNSAnswer(
            askedName: ObservedString("start.example"),
            addresses: usable ? [DNSAnswer.Address(address: NameWireMessages.address, timeToLive: 3600)] : [],
            aliasLinks: usable ? 1 : 0,
            recordsExamined: 2,
            recordsSkipped: usable ? 0 : 1,
            unusableNames: usable ? 0 : 2,
            isTruncated: false,
            limitsReached: []
        ))
    }

    static func dotted(_ labels: [[UInt8]]) -> String {
        text(Array(labels.map { $0.map(FrozenBytes.folded) }.joined(separator: [FrozenBytes.dot])))
    }
}

/// Text from bytes as a provider would hold it: where the bytes are not UTF-8, each byte of 0x80 or above is replaced,
/// and every rule refuses them.
func text(_ bytes: [UInt8]) -> String {
    String(validating: bytes, as: UTF8.self)
        ?? String(String.UnicodeScalarView(bytes.map { $0 < 0x80 ? Unicode.Scalar($0) : "\u{FFFD}" }))
}

func describe(_ bytes: [UInt8]?) -> String {
    bytes.map { "\"\(escaped($0))\"" } ?? "no name"
}

func escaped(_ bytes: [UInt8]) -> String {
    var shown = ""
    for byte in bytes.prefix(48) {
        if (0x21 ... 0x7E).contains(byte), byte != UInt8(ascii: "\\") {
            shown.append(Character(Unicode.Scalar(byte)))
        } else {
            shown += "\\x" + String(byte, radix: 16)
        }
    }
    return bytes.count > 48 ? shown + "…(\(bytes.count) bytes)" : shown
}

/// The first few disagreements, each with the input and where it came from.
struct Problems: CustomStringConvertible {
    private(set) var count = 0
    private var first: [String] = []

    var isEmpty: Bool {
        first.isEmpty
    }

    mutating func add(_ input: NameRuleInputs.Input, _ what: String) {
        count += 1
        if first.count < 5 {
            first.append("\(input.origin) \"\(escaped(input.bytes))\": \(what)")
        }
    }

    var description: String {
        "\(count) disagreements, the first: \(first.joined(separator: "; "))"
    }
}

/// Addresses to try: every first byte of IPv4 with chosen others, each also as an IPv4-mapped, an IPv4-compatible
/// and a NAT64 IPv6 address; every bit flipped and every byte value in every place of the IPv6 addresses that
/// matter; and seeded random addresses. The probe behind the plan ran all of 0.0.0.0/8 and 127.0.0.0/8 as well.
enum AddressSample {
    static let all: [InternetAddress] = {
        var addresses: [InternetAddress] = []
        let picks: [UInt8] = [0, 1, 127, 255]
        for first in UInt8.min ... UInt8.max {
            for second in picks {
                for third in picks {
                    for fourth in picks {
                        addresses.append(.ipv4(first, second, third, fourth))
                        let bits = UInt64(first) << 24 | UInt64(second) << 16 | UInt64(third) << 8 | UInt64(fourth)
                        addresses.append(.ipv6(high: 0, low: 0xFFFF_0000_0000 | bits))
                        addresses.append(.ipv6(high: 0, low: bits))
                        addresses.append(.ipv6(high: 0x0064_FF9B_0000_0000, low: bits))
                    }
                }
            }
        }
        let bases: [(UInt64, UInt64)] = [
            (0, 0), (0, 1), (0, 0xFFFF_0000_0000), (0, 0xFFFF_7F00_0001), (0, 0x7F00_0001),
            (0x0064_FF9B_0000_0000, 0x7F00_0001), (0x0064_FF9B_0000_0000, 0), (0xFE80_0000_0000_0000, 1),
        ]
        for (high, low) in bases {
            addresses.append(.ipv6(high: high, low: low))
            for bit in UInt64(0) ..< 64 {
                addresses.append(.ipv6(high: high ^ (1 << bit), low: low))
                addresses.append(.ipv6(high: high, low: low ^ (1 << bit)))
            }
            for place in 0 ..< 16 {
                for value in UInt8.min ... UInt8.max {
                    var octets = InternetAddress.ipv6(high: high, low: low).octets
                    octets[place] = value
                    if let address = InternetAddress(octets: octets) {
                        addresses.append(address)
                    }
                }
            }
        }
        var random = SeededRandom(seed: 0xADD5)
        for _ in 0 ..< 10000 {
            let value = random.next()
            addresses.append(.ipv4(
                UInt8(truncatingIfNeeded: value >> 24),
                UInt8(truncatingIfNeeded: value >> 16),
                UInt8(truncatingIfNeeded: value >> 8),
                UInt8(truncatingIfNeeded: value)
            ))
            let high = random.below(4) == 0 ? random.next() : 0
            let low = random.below(2) == 0
                ? random.next()
                : (random.next() & 0xFFFF_FFFF) | (random.below(2) == 0 ? 0xFFFF_0000_0000 : 0)
            addresses.append(.ipv6(high: high, low: low))
        }
        return addresses
    }()
}
