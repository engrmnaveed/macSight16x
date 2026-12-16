// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The network dropdown's input (A7c): the samples and their coding, the initializer's rules and that decoding keeps
/// them, the header's second line, the private address in every state, and the rates when one cannot be right. What
/// VoiceOver reads is in `NetworkDropdownSpokenTests`.
///
/// Every address here is for documentation or a private range (192.168.0.0/16, 2001:db8::/32): nothing is read from
/// the Mac the tests run on.
@MainActor
struct NetworkDropdownModelTests {
    private let formatter = VitalsFixture.formatter

    private func port(
        counted: Observed<Bool> = .known(true),
        isUp: Bool = true,
        ipv4: [String] = [],
        ipv6: [String] = []
    ) -> NetworkDropdown.Port {
        NetworkDropdownSamples.port(counted: counted, isUp: isUp, ipv4: ipv4, ipv6: ipv6)
    }

    private func address(_ ports: Observed<[NetworkDropdown.Port]>) -> NetworkDropdown.PrivateAddress {
        NetworkDropdownSamples.dropdown(ports: ports).privateAddress
    }

    // MARK: Coding

    @Test func `the samples survive coding unchanged`() throws {
        for model in [
            NetworkDropdownSamples.network, NetworkDropdownSamples.states, NetworkDropdownSamples.noAddress,
            NetworkDropdownSamples.ipv6Only, NetworkDropdownSamples.unavailable, NetworkDropdownSamples.rateStates,
        ] {
            let decoded = try JSONDecoder().decode(NetworkDropdown.self, from: JSONEncoder().encode(model))
            #expect(decoded == model)
        }
    }

    /// Decoding goes through the initializer, so what the initializer takes out, decoding takes out: an address with
    /// nothing readable in it (here a zero-width space) and one that comes twice.
    @Test func `decoding a port keeps the initializer's rules`() throws {
        let json = """
        {"isCounted":{"known":true},"isUp":true,
         "ipv4Addresses":[{"text":"\\u200B","truncated":false},{"text":"192.168.1.24","truncated":false},
                          {"text":"192.168.1.24","truncated":false}],
         "ipv6Addresses":[{"text":"   ","truncated":false}]}
        """
        let decoded = try JSONDecoder().decode(NetworkDropdown.Port.self, from: Data(json.utf8))
        #expect(decoded == port(ipv4: ["192.168.1.24"]))
        #expect(decoded.ipv4Addresses.count == 1)
        #expect(decoded.ipv6Addresses.isEmpty)
    }

    @Test func `decoding a model keeps the ports' rules`() throws {
        let sample = NetworkDropdownSamples.network
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(sample)) as? [String: Any])
        let dirty: [String: Any] = [
            "isCounted": ["known": true], "isUp": true,
            "ipv4Addresses": [
                ["text": "192.168.1.24", "truncated": false], ["text": "192.168.1.24", "truncated": false],
                ["text": "\u{200B}", "truncated": false],
            ],
            "ipv6Addresses": [] as [Any],
        ]
        object["ports"] = ["known": [dirty]]
        let decoded = try JSONDecoder().decode(
            NetworkDropdown.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
        #expect(decoded.privateAddress == .shown(["192.168.1.24"]))
        #expect(decoded.ports == .known([port(ipv4: ["192.168.1.24"])]))
    }

    @Test func `a model whose ports say neither known nor unknown does not decode`() throws {
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(NetworkDropdownSamples.network)) as? [String: Any]
        )
        object["ports"] = [String: Any]()
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(NetworkDropdown.self, from: JSONSerialization.data(withJSONObject: object))
        }
    }

    @Test func `the chart shows the hour before now`() {
        let window = NetworkDropdownSamples.network.window
        #expect(window.end == NetworkDropdownSamples.now)
        #expect(window.duration == 3600)
    }

    @Test func `an address is never put into a description`() {
        let described = String(describing: NetworkDropdownSamples.network)
            + String(reflecting: port(ipv4: ["192.168.1.24"]))
        #expect(!described.contains("192.168.1.24"))
        #expect(!described.contains("2001:db8"))
    }

    // MARK: The header's second line

    /// "Offline" only while the Mac is not connected; otherwise no second line: no network name, no "Connected
    /// through" (ruling on A7c).
    @Test func `the second line reads Offline only while the Mac is offline`() {
        let detail = { (isOffline: Bool) in
            NetworkDropdownSamples.dropdown(ports: .known([]), isOffline: isOffline).detail()
        }
        #expect(detail(true) == DropdownDetail("Offline"))
        #expect(detail(false) == nil)
        #expect(NetworkDropdownSamples.network.detail() == nil)
        #expect(NetworkDropdownSamples.states.detail() == DropdownDetail("Offline"))
    }

    // MARK: The private address

    @Test func `the private address says what the facts say`() {
        let cases = factsCases() + whichAddressCases() + portsThatShowNothingCases() + severalPortsCases()
        for item in cases {
            #expect(address(item.ports) == item.expected, "\(item.name)")
        }
    }

    /// Unknown is never "None": a port whose kind is not known yet may be a port that counts, so with an address on
    /// it and nothing else to show, the row has not read yet. Where something is shown, it is shown.
    @Test func `a port of unknown kind is never taken for no address`() {
        let unknown = Observed<Bool>.unknown(.notReported)
        #expect(address(.known([port(counted: unknown, ipv4: ["192.168.1.24"])])) == .notReadYet)
        #expect(address(.known([port(counted: .unknown(.notCovered), ipv6: ["2001:db8::24"])])) == .notReadYet)
        #expect(address(.known([port(counted: unknown, ipv4: ["192.168.1.24"]), port(ipv4: ["192.168.2.7"])]))
            == .shown(["192.168.2.7"]))
        #expect(address(.known([port(counted: unknown)])) == .none, "no address, whatever its kind")
        #expect(address(.known([port(counted: unknown, isUp: false, ipv4: ["192.168.1.24"])])) == .none)
    }

    /// The model does not trust its feed for which address is first: a port's addresses are put in the order of their
    /// text, as the sampler's facts keep them, whatever order they come in, so a port is the same port either way.
    @Test func `a port keeps its addresses in the order of their text`() throws {
        let shuffled = port(ipv4: ["192.168.1.24", "10.0.0.5", "172.16.0.9"], ipv6: ["2001:db8::7", "2001:db8::24"])
        let ordered = port(ipv4: ["10.0.0.5", "172.16.0.9", "192.168.1.24"], ipv6: ["2001:db8::24", "2001:db8::7"])
        #expect(shuffled.ipv4Addresses.map(\.untrusted) == ["10.0.0.5", "172.16.0.9", "192.168.1.24"])
        #expect(shuffled.ipv6Addresses.map(\.untrusted) == ["2001:db8::24", "2001:db8::7"])
        #expect(shuffled == ordered)
        #expect(address(.known([shuffled])) == .shown(["10.0.0.5"]))

        let json = """
        {"isCounted":{"known":true},"isUp":true,"ipv4Addresses":[{"text":"192.168.1.24","truncated":false},
         {"text":"10.0.0.5","truncated":false}],"ipv6Addresses":[]}
        """
        let decoded = try JSONDecoder().decode(NetworkDropdown.Port.self, from: Data(json.utf8))
        #expect(decoded.ipv4Addresses.map(\.untrusted) == ["10.0.0.5", "192.168.1.24"])
        #expect(address(.known([decoded])) == .shown(["10.0.0.5"]))
    }

    /// The row's state holds the Mac's own addresses, so printing or dumping it gives a placeholder for each, never the
    /// address.
    @Test func `what the row says is never printed with an address`() {
        let states: [NetworkDropdown.PrivateAddress] = [
            .notReadYet, .unavailable, .none, .shown(["192.168.1.24"]), .shown(["192.168.1.24", "2001:db8::24"]),
        ]
        for state in states {
            var dumped = ""
            dump(state, to: &dumped)
            for text in [String(describing: state), String(reflecting: state), "\(state)", dumped] {
                #expect(!text.contains("192.168") && !text.contains("2001:db8"), "\(state.description)")
            }
        }
        #expect(states.map(\.description) == [
            "notReadYet", "unavailable", "none", "shown(<address>)", "shown(<address>, <address>)",
        ])
    }

    @Test func `the samples hold each state`() {
        #expect(NetworkDropdownSamples.network.privateAddress == .shown(["192.168.1.24"]))
        #expect(NetworkDropdownSamples.states.privateAddress == .notReadYet)
        #expect(NetworkDropdownSamples.noAddress.privateAddress == .none)
        #expect(NetworkDropdownSamples.ipv6Only.privateAddress == .shown(["2001:db8:85a3::8a2e:370:7334"]))
        #expect(NetworkDropdownSamples.unavailable.privateAddress == .unavailable)
    }

    // MARK: The rates

    private func readouts(received: VitalMetric, sent: VitalMetric) -> DropdownRates {
        NetworkDropdownSamples.dropdown(ports: .known([]), received: received, sent: sent).rates(formatter)
    }

    private func rate(_ value: Double) -> VitalMetric {
        VitalsFixture.metric(.bytesPerSecond, VitalsFixture.flat(value))
    }

    /// A readout's number, unit and words, or `nil` when it shows something else.
    private func quantity(_ readout: VitalReadout) -> [String]? {
        guard case let .quantity(quantity) = readout.shown else { return nil }
        return [quantity.number, quantity.unit, quantity.spokenText]
    }

    @Test func `the sample reads the copy guide's rates`() {
        let rates = NetworkDropdownSamples.network.rates(formatter)
        #expect(quantity(rates.received) == ["4.2", "MB/s", "4.2 megabytes per second"])
        #expect(quantity(rates.sent) == ["310", "KB/s", "310 kilobytes per second"])
    }

    /// A rate is written exactly, never in the compact form of the tiles (copy guide §7): under 1 KB/s, bytes.
    @Test func `a small rate counts bytes`() {
        let rates = readouts(received: rate(0), sent: rate(512))
        #expect(quantity(rates.received) == ["0", "bytes/s", "0 bytes per second"])
        #expect(quantity(rates.sent) == ["512", "bytes/s", "512 bytes per second"])
    }

    /// A reading that cannot be right (negative, not a number) is "—", never zero, and the other rate is unharmed.
    @Test(arguments: [-1.0, -4_200_000, .nan, .infinity])
    func `a rate that cannot be right shows a dash`(value: Double) {
        let rates = readouts(received: rate(value), sent: rate(310_000))
        #expect(rates.received.shown == .invalid)
        #expect(rates.received.spoken == "no valid reading")
        #expect(quantity(rates.sent) == ["310", "KB/s", "310 kilobytes per second"])
    }

    @Test func `a rate with no value says why in its own words`() {
        let notRead = VitalMetric(unit: .bytesPerSecond, availability: .notAnsweredYet, series: .empty)
        let unavailable = VitalMetric(
            unit: .bytesPerSecond,
            availability: .unavailable(.notSupportedBySystem),
            series: .empty
        )
        let inGap = VitalMetric(unit: .bytesPerSecond, availability: .available, series: VitalSeries(
            readInterval: 1,
            points: (0 ... 50).map { VitalsFixture.point(TimeInterval($0), 1000) },
            gaps: [VitalsFixture.gap(55, 60)]
        ))
        let rates = readouts(received: notRead, sent: unavailable)
        #expect(rates.received.shown == .placeholderBlock)
        #expect(rates.sent.shown == .word("Unavailable"))
        #expect(rates.sent.help == "Not available on this version of macOS.")
        #expect(readouts(received: inGap, sent: notRead).received.shown == .word("No reading"))
    }
}

/// One state of the row as a table's line: the facts, and what the row says.
struct NetworkAddressCase: Sendable {
    let name: String
    let ports: Observed<[NetworkDropdown.Port]>
    let expected: NetworkDropdown.PrivateAddress
}

/// The tables of the private address, one function for each kind of case.
@MainActor
private extension NetworkDropdownModelTests {
    /// Where the facts are not known, and where one port shows an address.
    func factsCases() -> [NetworkAddressCase] {
        [
            NetworkAddressCase(name: "not read yet", ports: .unknown(.notReported), expected: .notReadYet),
            NetworkAddressCase(name: "not covered", ports: .unknown(.notCovered), expected: .unavailable),
            NetworkAddressCase(name: "read, no interface at all", ports: .known([]), expected: .none),
            NetworkAddressCase(
                name: "a port that is up with an IPv4 address",
                ports: .known([port(ipv4: ["192.168.1.24"])]),
                expected: .shown(["192.168.1.24"])
            ),
            NetworkAddressCase(
                name: "IPv6 only",
                ports: .known([port(ipv6: ["2001:db8::24"])]),
                expected: .shown(["2001:db8::24"])
            ),
            NetworkAddressCase(
                name: "both families: the IPv4 address",
                ports: .known([port(ipv4: ["192.168.1.24"], ipv6: ["2001:db8::24"])]),
                expected: .shown(["192.168.1.24"])
            ),
        ]
    }

    /// Which address is first, whatever order a feed gives them in.
    func whichAddressCases() -> [NetworkAddressCase] {
        [
            NetworkAddressCase(
                name: "two IPv4 addresses on one port: the first in the order of their text",
                ports: .known([port(ipv4: ["10.0.0.5", "192.168.1.24"])]),
                expected: .shown(["10.0.0.5"])
            ),
            NetworkAddressCase(
                name: "the same two, given the other way round",
                ports: .known([port(ipv4: ["192.168.1.24", "10.0.0.5"])]),
                expected: .shown(["10.0.0.5"])
            ),
            NetworkAddressCase(
                name: "two IPv6 addresses on a port with no IPv4 address, given out of order",
                ports: .known([port(ipv6: ["2001:db8::7", "2001:db8::24"])]),
                expected: .shown(["2001:db8::24"])
            ),
        ]
    }

    /// Ports and addresses that are not shown.
    func portsThatShowNothingCases() -> [NetworkAddressCase] {
        [
            NetworkAddressCase(
                name: "a port that is down",
                ports: .known([port(isUp: false, ipv4: ["192.168.1.24"])]),
                expected: .none
            ),
            NetworkAddressCase(
                name: "something that is not a port, such as a tunnel or loopback",
                ports: .known([port(counted: .known(false), ipv4: ["127.0.0.1"])]),
                expected: .none
            ),
            NetworkAddressCase(name: "a port that is up with no address", ports: .known([port()]), expected: .none),
            NetworkAddressCase(
                name: "an address with nothing readable is no address",
                ports: .known([port(ipv4: ["\u{200B}", " "], ipv6: ["2001:db8::24"])]),
                expected: .shown(["2001:db8::24"])
            ),
            NetworkAddressCase(
                name: "nothing readable at all",
                ports: .known([port(ipv4: ["\u{200B}"], ipv6: [" "])]),
                expected: .none
            ),
        ]
    }

    /// Where more than one port has something to say.
    func severalPortsCases() -> [NetworkAddressCase] {
        let wifi = port(ipv4: ["192.168.1.24"])
        return [
            NetworkAddressCase(
                name: "two ports, in the order given",
                ports: .known([wifi, port(ipv4: ["192.168.2.7"])]),
                expected: .shown(["192.168.1.24", "192.168.2.7"])
            ),
            NetworkAddressCase(
                name: "a port with IPv6 only beside one with IPv4",
                ports: .known([wifi, port(ipv6: ["2001:db8::7"])]),
                expected: .shown(["192.168.1.24", "2001:db8::7"])
            ),
            NetworkAddressCase(
                name: "the same address on two ports is shown once",
                ports: .known([wifi, port(ipv4: ["192.168.1.24"])]),
                expected: .shown(["192.168.1.24"])
            ),
            NetworkAddressCase(
                name: "a port that is up and one that is down",
                ports: .known([wifi, port(isUp: false, ipv4: ["192.168.3.3"])]),
                expected: .shown(["192.168.1.24"])
            ),
            NetworkAddressCase(
                name: "a port beside loopback",
                ports: .known([port(counted: .known(false), ipv4: ["127.0.0.1"]), wifi]),
                expected: .shown(["192.168.1.24"])
            ),
        ]
    }
}
