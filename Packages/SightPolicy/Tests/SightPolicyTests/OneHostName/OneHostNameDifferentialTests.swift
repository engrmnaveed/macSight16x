// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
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
            let wire = HostName(observedBytes: input.bytes.span)
            let checked = HostName.isObservedName(input.bytes.span)
            accepted += old == nil ? 0 : 1
            if old != oldPolicy || name?.bytes != old || wire?.bytes != old || checked != (old != nil) {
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
        let structured = NameRuleInputs.structured.count
        print("Observed names: \(Self.inputs.count) inputs (\(structured) structured), \(accepted) names")
        #expect(accepted > 1000)
    }

    @Test func `an observed name is within a domain exactly when the old matching said so`() {
        var problems = Problems()
        let domains = ["code.example", "x.example", "a.b", "b.c", "xn--a.b", "a-b.example"].map { Array($0.utf8) }
        let observed = ["code.example", "api.code.example", "a.b", "x.a.b", "_x.a.b", "evilcode.example", "b"]
            .map { Array($0.utf8) }
        for input in Self.inputs {
            let asObserved = FrozenObservedName.observe(ObservedString(text(input.bytes)))
            let asDomain = try? Self.listed(FrozenDomainName.parse(text(input.bytes))).get()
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

    /// The written form reads a name as the old parser did. The policy does too, with one change. B6: a name the old
    /// parser read that has more labels than a list holds is refused.
    @Test func `a written or typed name is read as the old domain-name parser read it, refusal included, but for B6`() {
        var problems = Problems()
        var changed = 0
        for input in Self.inputs {
            let written = text(input.bytes)
            let old = FrozenDomainName.parse(written)
            let new = Result { () throws(ModelRefusal) in try DomainName(written).host.bytes }
            let oldTyped = FrozenDomainName.typed(written)
            let newTyped = Result { () throws(ModelRefusal) in try DomainName(typed: written).host.bytes }
            let core = Result { () throws(HostNameRefusal) in try HostName(written: written).bytes }
            let coreTyped = Result { () throws(HostNameRefusal) in try HostName(typed: written).bytes }
            changed += Self.listed(oldTyped) == oldTyped ? 0 : 1
            if new != Self.listed(old) || newTyped != Self.listed(oldTyped) || core.mapError(Self.modelRefusal) != old
                || coreTyped.mapError(Self.modelRefusal) != oldTyped
            {
                problems.add(
                    input,
                    "old \(old) and \(oldTyped), new \(new) and \(newTyped), core \(core) and \(coreTyped)"
                )
            }
        }
        #expect(problems.isEmpty, "\(problems)")
        #expect(changed > 10, "\(changed)")
    }

    @Test func `a model host in a registry file reads exactly as the registry's old rule read it`() {
        var problems = Problems()
        var read = 0
        for input in Self.inputs {
            let written = text(input.bytes)
            let old = FrozenRegistryText.isHost(written)
            let isWritten = (try? HostName(written: written)) != nil
            let file = Self.registryFile(modelHost: written)
            let new = Result { () throws(RegistryRefusal) in try AgentRegistry(decoding: file) }
            switch new {
            case let .success(registry):
                read += 1
                let hosts = registry.entries.first?.modelHosts.map { Array($0.untrusted.utf8) }
                if !old || !isWritten || hosts != [Array(written.utf8)] {
                    problems.add(input, "old \(old), written form \(isWritten), read")
                }
            case let .failure(refusal):
                // Text past the reader's limit for any string is refused before any rule for hosts is applied.
                let expected: RegistryRefusal =
                    written.utf8.count > RegistryLimits.stringBytes ? .textTooLong : .badHost
                if old || isWritten || refusal != expected {
                    problems.add(input, "old \(old), written form \(isWritten), refused: \(refusal)")
                }
            }
        }
        #expect(problems.isEmpty, "\(problems)")
        print("Model hosts: \(read) of \(Self.inputs.count) inputs read as a registry file's model host")
        #expect(read > 1000)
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
        print("Server names: B1 \(changed.addressLike) inputs, B2 \(changed.finalDot) inputs")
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
        print("DNS names: B3 \(changed.asked) inputs, B4 \(changed.alias) inputs")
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
            // What the knowledge base reads: the class and the side of the flow.
            let classDestination = address.addressClass.isThisMac(asFarEndOf: .outbound)
            let classSource = address.addressClass.isThisMac(asFarEndOf: .inbound)
            let oldDestination = FrozenThisMac.isThisMacAsDestination(address)
            let oldSource = FrozenThisMac.isThisMacAsSource(address)
            if new != old || destination != oldDestination || source != oldSource || classDestination != oldDestination
                || classSource != oldSource,
               problems.count < 5
            {
                problems.append("\(address.octets): class \(old) became \(new), destination \(destination)")
            }
        }
        #expect(problems.isEmpty, "\(problems)")
        print("Addresses: \(checked)")
        #expect(checked > 100_000)
    }
}
