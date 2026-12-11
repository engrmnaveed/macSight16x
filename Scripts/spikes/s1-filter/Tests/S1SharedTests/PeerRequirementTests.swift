// SPDX-License-Identifier: Apache-2.0

@testable import S1Shared
import Testing

/// Each end's requirement for the other is fixed text and its own two values, and nothing else. The values here are
/// made up (EXAMPLETM1 is no team). Whether the system accepts the text is tested on the test Mac only: the signing
/// rule (Scripts/check-signing.swift) keeps code requirements from being made anywhere but in their one place.
struct PeerRequirementTests {
    private static let team = "EXAMPLETM1"

    @Test func `the host holds the filter to the same team and the filter's identifier`() {
        let text = PeerRequirement.text(forPeerOf: .host, ownTeam: Self.team, ownIdentifier: "com.example.app")
        #expect(
            text == "anchor apple generic and identifier \"com.example.app.filter\""
                + " and certificate leaf[subject.OU] = \"" + Self.team + "\""
        )
    }

    @Test func `the filter holds the host to the same team and the host's identifier`() {
        let text = PeerRequirement.text(forPeerOf: .filter, ownTeam: Self.team, ownIdentifier: "com.example.app.filter")
        #expect(
            text == "anchor apple generic and identifier \"com.example.app\""
                + " and certificate leaf[subject.OU] = \"" + Self.team + "\""
        )
    }

    @Test(arguments: [
        (String?.none, String?.some("com.example.app.filter")),
        ("EXAMPLETM", "com.example.app.filter"),
        ("EXAMPLETM12", "com.example.app.filter"),
        ("exampletm1", "com.example.app.filter"),
        ("EXAMPLETM\"", "com.example.app.filter"),
        ("EXAMPLETM1", nil),
        ("EXAMPLETM1", "com.example.app"),
        ("EXAMPLETM1", "com.example\".filter"),
        ("EXAMPLETM1", "com..example.filter"),
        ("EXAMPLETM1", ".filter"),
        ("EXAMPLETM1", "com.example app.filter"),
    ] as [(String?, String?)])
    func `a value of any other form gives no requirement`(team: String?, identifier: String?) {
        #expect(PeerRequirement.text(forPeerOf: .filter, ownTeam: team, ownIdentifier: identifier) == nil)
    }

    @Test func `the Mach service name is the group and .filter`() {
        #expect(
            PeerRequirement.serviceName(ownTeam: Self.team, hostIdentifier: "com.example.app")
                == Self.team + ".com.example.app.filter"
        )
        #expect(PeerRequirement.serviceName(ownTeam: nil, hostIdentifier: "com.example.app") == nil)
        #expect(PeerRequirement.serviceName(ownTeam: Self.team, hostIdentifier: "x") == nil)
    }

    @Test func `this unsigned test process has no team, so it would get no requirement`() {
        let own = OwnSignature.read()
        if own.team == nil {
            #expect(PeerRequirement.text(forPeerOf: .host, ownTeam: own.team, ownIdentifier: own.identifier) == nil)
        }
    }
}
