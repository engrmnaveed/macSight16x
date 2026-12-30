// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightPolicy
import Testing

/// An app is named by a signature anchored to Apple, never by a path or a name.
@Suite("App signatures")
struct AppSignatureTests {
    static func identity(
        team: String? = "EXAMPLETM1",
        id: String = "com.example.editor",
        platform: Bool = false,
        adHoc: Bool = false,
        validity: SignatureValidity = .anchoredToApple
    ) -> SigningIdentity {
        SigningIdentity(
            signingIdentifier: ObservedString(id),
            teamIdentifier: team.map(ObservedString.init),
            isPlatformBinary: platform,
            isAdHoc: adHoc,
            validity: validity
        )
    }

    /// Also the signature of an app that sets the platform flag on its own Developer ID signature: a provider gives the
    /// flag only for Apple's own software (`SigningIdentity.isPlatformBinary`), so a rule for the app holds it as ever.
    @Test func `a signature anchored to Apple names its app`() throws {
        let signature = try #require(AppSignature(Self.identity()))
        #expect(try signature == AppSignature(team: "EXAMPLETM1", signingIdentifier: "com.example.editor"))
    }

    @Test(arguments: [
        ("of nobody", .ofNobody),
        ("not checked", identity(validity: .notChecked)),
        ("invalid", identity(validity: .invalid)),
        ("not anchored to Apple", identity(validity: .validWithoutAppleAnchor)),
        ("ad hoc", identity(adHoc: true)),
        ("part of macOS", identity(platform: true)),
        ("no team", identity(team: nil)),
        ("an empty team", identity(team: "")),
        ("a lower-case team", identity(team: "exampletm1")),
        ("a team with a Kelvin sign", identity(team: "EXAMPLET\u{212A}1")),
        ("a signing identifier with a space", identity(id: "com.example editor")),
        ("a signing identifier with a Kelvin sign", identity(id: "com.example.\u{212A}it")),
        ("a signing identifier that was cut", identity(id: String(repeating: "a", count: 5000))),
    ])
    func `any other signature names no app`(_ what: String, identity: SigningIdentity) {
        #expect(AppSignature(identity) == nil, "\(what)")
    }

    @Test func `identifiers are refused unless of their form`() {
        #expect(throws: ModelRefusal.teamNotAllowed) {
            try AppSignature(team: "EXAMPLE", signingIdentifier: "com.example.editor")
        }
        #expect(throws: ModelRefusal.signingIdentifierNotAllowed) {
            try AppSignature(team: "EXAMPLETM1", signingIdentifier: "")
        }
        #expect(throws: ModelRefusal.signingIdentifierNotAllowed) {
            try AppSignature(team: "EXAMPLETM1", signingIdentifier: String(repeating: "a", count: 256))
        }
        #expect(throws: (any Error).self) {
            try Coding.decode(AppSignature.self, json: #"{"team":"exampletm1","signingIdentifier":"com.example"}"#)
        }
    }
}
