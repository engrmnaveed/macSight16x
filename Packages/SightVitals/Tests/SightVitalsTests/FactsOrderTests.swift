// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// The lists of facts, each in the order its type states, whatever order they were read or decoded in. Names, UUIDs
/// and paths are made up; the addresses are from the blocks kept for documentation.
struct FactsOrderTests {
    static func volume(_ instance: String) -> DiskVolume {
        DiskVolume(
            instance: .named(ObservedString(instance)),
            name: .known(ObservedString("Made-up Volume")),
            isStartup: .known(false),
            isInternal: .known(true),
            isRemovable: .known(false),
            isLocal: true
        )
    }

    static func drive(_ name: String) -> DiskDrive {
        DiskDrive(name: ObservedString(name), location: .known(.builtIn), isVirtual: .known(false))
    }

    static func interface(_ name: String, ipv4: [String] = [], ipv6: [String] = []) -> NetworkInterfaceFacts {
        NetworkInterfaceFacts(
            name: ObservedString(name),
            kind: .known(.wired),
            isUp: true,
            ipv4Addresses: ipv4.map(NetworkAddress.init),
            ipv6Addresses: ipv6.map(NetworkAddress.init)
        )
    }

    /// Decodes facts from the list given, coded as the facts' only key, as a demo fixture holds them.
    static func decoded<Facts: VitalsFacts>(
        _: Facts.Type,
        key: String,
        from list: some Encodable
    ) throws -> Facts {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = try #require(String(bytes: encoder.encode(list), encoding: .utf8))
        return try Coding.decode(Facts.self, fromJSON: #"{"\#(key)":\#(json)}"#)
    }

    @Test func `volumes are in the order of their instances' text, however they were listed or decoded`() throws {
        // "/" comes before the digits in the text, so a volume known by where it is mounted comes first here.
        let ordered = ["/Volumes/Made-up", DiskFixtures.startupUUID, DiskFixtures.otherBackupUUID].map(Self.volume)
        let listed = [ordered[2], ordered[0], ordered[1]]
        #expect(DiskSpaceFacts(volumes: listed).volumes == ordered)
        #expect(DiskSpaceFacts(volumes: listed) == DiskSpaceFacts(volumes: listed.reversed()))
        #expect(try Self.decoded(DiskSpaceFacts.self, key: "volumes", from: listed).volumes == ordered)
    }

    @Test func `drives are in the order of their names' text, however they were listed or decoded`() throws {
        let ordered = ["disk0", "disk10", "disk2"].map(Self.drive)
        let listed = [ordered[2], ordered[0], ordered[1]]
        #expect(DiskIOFacts(drives: listed).drives == ordered)
        #expect(DiskIOFacts(drives: listed) == DiskIOFacts(drives: listed.reversed()))
        #expect(try Self.decoded(DiskIOFacts.self, key: "drives", from: listed).drives == ordered)
    }

    @Test func `interfaces are in the order of their names, and addresses of their text`() throws {
        let listed = [
            Self.interface("lo0", ipv4: ["127.0.0.1"], ipv6: ["fe80::1", "::1"]),
            Self.interface("en0", ipv4: ["198.51.100.7", "192.0.2.7"], ipv6: ["fe80::7", "2001:db8::7"]),
        ]
        let ordered = [
            Self.interface("en0", ipv4: ["192.0.2.7", "198.51.100.7"], ipv6: ["2001:db8::7", "fe80::7"]),
            Self.interface("lo0", ipv4: ["127.0.0.1"], ipv6: ["::1", "fe80::1"]),
        ]
        #expect(NetworkFacts(interfaces: listed).interfaces == ordered)
        #expect(NetworkFacts(interfaces: listed) == NetworkFacts(interfaces: listed.reversed()))
        #expect(try Self.decoded(NetworkFacts.self, key: "interfaces", from: listed).interfaces == ordered)
    }

    @Test func `an index comes before a name, and a whole text before the same text cut`() {
        let whole = ObservedString(String(repeating: "a", count: ObservedString.byteLimit))
        let cut = ObservedString(String(repeating: "a", count: ObservedString.byteLimit + 1))
        #expect(whole.untrusted == cut.untrusted)
        #expect(whole.sortsBefore(cut))
        #expect(!cut.sortsBefore(whole))
        #expect(!whole.sortsBefore(whole))

        let instances: [MetricInstance] = [.index(2), .index(10), .named(ObservedString("a")), .named(whole)]
        for (position, instance) in instances.enumerated() {
            for (otherPosition, other) in instances.enumerated() {
                #expect(instance.sortsBefore(other) == (position < otherPosition))
            }
        }
    }
}
