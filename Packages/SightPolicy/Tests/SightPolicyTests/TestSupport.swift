// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightPolicy
import Testing

/// Addresses written as text, for tables. Test code only: the model never parses address text.
enum Address {
    /// An IPv4 address from dotted text, such as `192.0.2.1`.
    static func v4(_ text: String) -> InternetAddress {
        let parts = text.split(separator: ".").map { UInt8($0)! }
        precondition(parts.count == 4, "an IPv4 address has four parts")
        return .ipv4(parts[0], parts[1], parts[2], parts[3])
    }

    /// An IPv6 address from its usual text, with `::` and a dotted IPv4 tail allowed, such as `::ffff:10.0.0.1`.
    static func v6(_ text: String) -> InternetAddress {
        func groups(_ part: Substring) -> [UInt16] {
            guard !part.isEmpty else { return [] }
            return part.split(separator: ":").flatMap { group -> [UInt16] in
                if group.contains(".") {
                    let bytes = v4(String(group)).octets
                    return [UInt16(bytes[0]) << 8 | UInt16(bytes[1]), UInt16(bytes[2]) << 8 | UInt16(bytes[3])]
                }
                return [UInt16(group, radix: 16)!]
            }
        }
        let halves = text.components(separatedBy: "::")
        let head = groups(Substring(halves[0]))
        let tail = halves.count > 1 ? groups(Substring(halves[1])) : []
        let all = head + [UInt16](repeating: 0, count: 8 - head.count - tail.count) + tail
        precondition(all.count == 8, "an IPv6 address has eight groups")
        let bytes = all.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }
        return InternetAddress(octets: bytes)!
    }

    /// Either family, by whether the text has a colon.
    static func any(_ text: String) -> InternetAddress {
        text.contains(":") ? v6(text) : v4(text)
    }

    /// A block from text such as `10.0.0.0/8`.
    static func range(_ text: String) -> AddressRange {
        let parts = text.split(separator: "/")
        return try! AddressRange(prefix: any(String(parts[0])), length: UInt8(parts[1])!)
    }
}

/// Values the tests build flows and entries from. Every name is under a reserved name (`.example`) and every address
/// is in a documentation, private or loopback block.
enum Fixture {
    static let agent = AgentKey(rawValue: "example-agent")
    static let otherAgent = AgentKey(rawValue: "other-agent")
    static let agentActor = try! ActorRef.agent(key: agent)
    static let otherAgentActor = try! ActorRef.agent(key: otherAgent)
    static let sessionSubject = try! RuleSubject.session(root: root)
    static let projectSubject = try! RuleSubject.agentInProject(agent: agent, project: project)
    static let grantSession = try! Grant.Subject.session(root: root)
    static let project = ProjectID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!)
    static let root = SessionRoot(
        process: ProcessKey(pid: 4242, startMicroseconds: 1_796_000_000_000_000),
        agent: agent,
        rule: .codeSignature
    )
    static let documentationAddress = Address.v4("192.0.2.10")

    static func domain(_ text: String) -> DomainName {
        try! DomainName(text)
    }

    static func name(_ text: String, _ source: NameSource = .flow) -> ObservedHostName {
        ObservedHostName(name: ObservedString(text), source: source)
    }

    /// A destination with the given names, at a documentation address and port 443, outbound unless stated.
    static func destination(
        _ names: [ObservedHostName] = [],
        address: InternetAddress? = documentationAddress,
        port: UInt16 = 443,
        direction: Observed<Direction> = .known(.outbound)
    ) -> FlowDestination {
        FlowDestination(
            names: names,
            remote: address.map { .known(Endpoint(address: $0, port: port)) } ?? .unknown(.notReported),
            direction: direction
        )
    }

    /// A destination named only by one name from the flow itself: a bound name.
    static func named(_ text: String) -> FlowDestination {
        destination([name(text)])
    }

    /// A destination at one address with no name.
    static func at(_ address: InternetAddress) -> FlowDestination {
        destination(address: address)
    }

    static func id(_ last: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-4000-8000-%012X", last))!
    }
}

extension FlowDestination {
    /// Names that make a destination with the same names, and with a second one if this was given any.
    var given: [ObservedHostName] {
        names + seconds
    }

    /// A second name from a source that gave this destination one, if it was given any: it takes no name's place.
    var seconds: [ObservedHostName] {
        let first = names.first { Self.mostNames(from: $0.source) == 1 }
        guard secondNamesLeftOut > 0, let first else { return [] }
        return [Fixture.name("second.example", first.source)]
    }
}

/// A stand-in for the knowledge base and the registry, on reserved names.
struct StandInExpansion: TargetExpansion {
    static let codeHosting: [DestinationPattern] = [
        .domain(Fixture.domain("code.example")),
        .range(Address.range("198.51.100.0/24")),
    ]
    static let service: [DestinationPattern] = [.host(Fixture.domain("api.service.example"))]
    static let modelHosts: [DestinationPattern] = [.host(Fixture.domain("api.model.example"))]

    func patterns(forCategory category: CategoryKey) -> [DestinationPattern] {
        category == .codeHosting ? Self.codeHosting : []
    }

    func patterns(forService service: ServiceKey) -> [DestinationPattern] {
        service.rawValue == "example-service" ? Self.service : []
    }

    func modelProviderPatterns(forAgent agent: AgentKey) -> [DestinationPattern] {
        agent == Fixture.agent ? Self.modelHosts : []
    }

    func connectedServicePatterns(forAgent _: AgentKey) -> [DestinationPattern] {
        []
    }
}

/// Coding helpers. Policies are stored and exported as JSON and travel to the filter, so each is tried as JSON and
/// as a binary property list.
enum Coding {
    static func throughJSON<Value: Codable>(_ value: Value) throws -> Value {
        try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(value))
    }

    /// A property list cannot hold a bare value at the top, so the value travels inside an array.
    static func throughPropertyList<Value: Codable>(_ value: Value) throws -> Value {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let decoded = try PropertyListDecoder().decode([Value].self, from: encoder.encode([value]))
        return try #require(decoded.first)
    }

    static func decode<Value: Decodable>(_: Value.Type, json: String) throws -> Value {
        try JSONDecoder().decode(Value.self, from: Data(json.utf8))
    }
}
