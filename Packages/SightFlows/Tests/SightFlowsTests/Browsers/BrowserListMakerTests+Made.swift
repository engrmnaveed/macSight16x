// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
import Testing

/// What the tests of a list that was made ask of it: whether where a made-up program connects may be stored.
extension BrowserListMakerTests {
    static let orbit = MadeApps.app("Orbit", "com.example.orbit")

    /// Of a helper in an app, by who signed the helper: the team of most of the made-up apps, or `.notKnown` where
    /// nobody could read it. No list has the helper's own identifier.
    static func keepsHelper(
        of app: InstalledApp, signedBy signer: BrowserSigner = .team("EXAMPLETM1"), _ list: BrowserList
    ) -> Bool {
        let helper = ObservedString(app.place.untrusted + "/Contents/Frameworks/Helper.app/Contents/MacOS/Helper")
        return list.keepsFarEnds(ofProgramAt: .known(helper), signing: signature(of: signer))
    }

    /// Of a program outside the app that the app started, as the pipeline attributes it.
    static func keepsStarted(
        by app: InstalledApp, signedBy signer: BrowserSigner, _ list: BrowserList
    ) throws -> Bool {
        var process = MadeProcess(pid: 10, bundle: app.place.untrusted)
        process.signedAt = signature(of: signer).value == nil ? nil : 0
        process.signing = signature(of: signer).value ?? process.signing
        let joiner = FlowJoiner(personUserID: 501, agents: .none, browsers: list)
        let attribution = try joiner.attribution(of: .known(process.key), process.answer(at: 0), .init())
        return !list.clearsFarEnd(of: attribution)
    }

    private static func signature(of signer: BrowserSigner) -> FlowFact<SigningIdentity> {
        switch signer {
        case let .team(team): .known(MadeProcess.signature("com.example.a-helper", team: team))
        case .macOS: .known(MadeProcess.signature("com.example.a-helper", team: nil, isPlatformBinary: true))
        case .notKnown: .unknown(.notReported)
        }
    }

    /// Each browser of Sight's own list, as an app that is installed.
    static func ownApps(
        _ shipped: ShippedLists, _ validity: SignatureValidity = .anchoredToApple
    ) throws -> [InstalledApp] {
        try shipped.browsers.entries.filter { $0.kind == .browser }.map { entry in
            let own = try #require(entry.programs.first)
            return MadeApps.app(
                entry.name.untrusted, own.signingIdentifier.untrusted, team: own.team?.untrusted,
                in: own.team == nil ? "/System/Volumes/Preboot/Cryptexes/App/System/Applications" : "/Volumes/Work",
                validity: validity
            )
        }
    }

    /// Who signs a made-up app of Sight's own list.
    static func signer(of app: InstalledApp) -> BrowserSigner {
        app.signing?.teamIdentifier.map { .team($0.untrusted) } ?? .macOS
    }
}
