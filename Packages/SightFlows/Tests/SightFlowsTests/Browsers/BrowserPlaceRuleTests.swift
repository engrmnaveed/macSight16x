// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import Testing

/// What a place on the list of browsers covers: the programs of whoever signs the browser there, and no other's
/// (store.md §15.9). Whoever signs there, a program is asked about by its own signature. That it is somebody else's
/// only a confirmed one says there, or the kernel's word that there is none.
struct BrowserPlaceRuleTests {
    private static let app = "/Applications/Example Browser.app"

    /// What a signature says to one signer's place.
    enum Says {
        /// It is that signer's.
        case itsOwn
        /// It is somebody else's, or one that anybody can write, and the check confirmed it. Or there is none, by the
        /// kernel's word.
        case anothers
        /// It doesn't name that signer, and the check confirmed nothing. Whatever it names is no word of whose it is.
        case notConfirmed
        /// Nothing: it was not read.
        case nothing
    }

    /// One signature, and what it says where a team signs, and where macOS does.
    struct Signed: CustomTestStringConvertible {
        let testDescription: String
        let signing: FlowFact<SigningIdentity>
        let toTeam: Says
        let toMacOS: Says

        init(_ name: String, _ signing: FlowFact<SigningIdentity>, team: Says, macOS: Says) {
            testDescription = name
            self.signing = signing
            toTeam = team
            toMacOS = macOS
        }
    }

    private static func made(
        team: String? = "EXAMPLEWEB",
        _ validity: SignatureValidity = .anchoredToApple,
        isAdHoc: Bool = false
    ) -> FlowFact<SigningIdentity> {
        .known(MadeProcess.signature(
            "com.example.any", team: team, validity: validity, isPlatformBinary: team == nil, isAdHoc: isAdHoc
        ))
    }

    static let signatures = [
        Signed("the team's, checked", made(), team: .itsOwn, macOS: .anothers),
        // Its file was changed or replaced since it started, or nobody has checked it yet.
        Signed("the team's, no longer valid", made(.invalid), team: .itsOwn, macOS: .notConfirmed),
        Signed("the team's, not checked", made(.notChecked), team: .itsOwn, macOS: .notConfirmed),
        Signed("one that says the team and is ad hoc", made(isAdHoc: true), team: .anothers, macOS: .anothers),
        Signed(
            "one that says the team and does not lead to Apple", made(.validWithoutAppleAnchor),
            team: .anothers, macOS: .anothers
        ),
        Signed("another team's", made(team: "EXAMPLETEAM"), team: .anothers, macOS: .anothers),
        // A team is ten letters and digits to a byte, and one that was cut may be any.
        Signed("a team's that begins alike", made(team: "EXAMPLEWEB2"), team: .anothers, macOS: .anothers),
        Signed("macOS's", made(team: nil), team: .anothers, macOS: .itsOwn),
        // As a damaged row can say. The reader leaves the flag out of any that isn't valid.
        Signed("macOS's, no longer valid", made(team: nil, .invalid), team: .notConfirmed, macOS: .itsOwn),
        Signed(
            "one that says macOS and does not lead to Apple", made(team: nil, .validWithoutAppleAnchor),
            team: .anothers, macOS: .anothers
        ),
        Signed(
            "nobody's: ad hoc",
            .known(MadeProcess.signature(
                "com.example.any", team: nil, validity: .validWithoutAppleAnchor, isAdHoc: true
            )),
            team: .anothers, macOS: .anothers
        ),
        // By the kernel's word, and not by the file alone.
        Signed("none, as nobody signed the program", .known(.ofNobody), team: .anothers, macOS: .anothers),
        Signed("one that is still to come", .unknown(.notReported), team: .nothing, macOS: .nothing),
        Signed("one that cannot be read", .unknown(.notCovered), team: .nothing, macOS: .nothing),
    ] + unconfirmed

    /// Where a program is, and whom the session seam names for it.
    enum Place: CaseIterable {
        /// In the app, and named as the app.
        case inside
        /// In the app, and named as macOS or by its own path, as one is that nothing ties to the app.
        case insideAlone, insideItself
        /// Elsewhere, started by the app and named as the app.
        case elsewhere
        /// Nobody knows where. It is named as the app.
        case notKnown

        var isInside: Bool {
            self == .inside || self == .insideAlone || self == .insideItself
        }

        var path: FlowFact<ObservedString> {
            switch self {
            case .inside, .insideAlone, .insideItself: .known(ObservedString(app + "/Contents/Helpers/any"))
            case .elsewhere: .known(ObservedString("/opt/example/bin/any"))
            case .notKnown: .unknown(.notReported)
            }
        }

        var actor: AttributedActor {
            switch self {
            case .inside, .elsewhere, .notKnown: .app(bundlePath: ObservedString(app))
            case .insideAlone: .system
            case .insideItself: .program(path: ObservedString(app + "/Contents/Helpers/any"))
            }
        }
    }

    private static func list(_ signer: BrowserSigner) -> BrowserList {
        BrowserList(bundlePaths: [ObservedString(app)], signer: signer, signatures: [])
    }

    static func attribution(
        _ place: Place, _ signing: FlowFact<SigningIdentity>, actor: AttributedActor? = nil
    ) throws -> FlowAttribution {
        try FlowAttribution(
            process: FlowProcess(
                key: Fixture.processKey, path: place.path, name: .unknown(.notReported), signing: signing,
                parent: .unknown(.notReported), account: .unknown(.notReported)
            ),
            actor: FlowActor(of: actor ?? place.actor, sessionKind: nil),
            rootProgram: nil,
            strength: .observed,
            chainComplete: nil,
            rootRunning: nil,
            joinFlags: [],
            tool: .subjectItself
        )
    }

    /// What is decided where a signature says so much of a program at a place.
    private static func expected(_ says: Says, _ place: Place, isVerified: Bool) -> BrowserDecision {
        switch (says, place) {
        case (.itsOwn, _): .browser
        // Knowing where it is could still make it one.
        case (_, .notKnown): .mayBeBrowser
        case (.anothers, _): .kept(isVerified ? .signature : .path)
        // It stands under the browser's name, and nobody can say that it isn't the browser's.
        case (.nothing, .elsewhere), (.notConfirmed, .elsewhere): .mayBeBrowser
        case (.nothing, _), (.notConfirmed, _): .unreadInPlace
        }
    }

    @Test(arguments: signatures, Place.allCases)
    func `a place covers whom its signer signed, and holds back whom nothing tells from it for sure`(
        signed: Signed, place: Place
    ) throws {
        let isVerified = signed.signing.value?.validity == .anchoredToApple
        let attribution = try Self.attribution(place, signed.signing)
        for (signer, says) in [(BrowserSigner.team("EXAMPLEWEB"), signed.toTeam), (.macOS, signed.toMacOS)] {
            let list = Self.list(signer)
            let expected = Self.expected(says, place, isVerified: isVerified)
            #expect(BrowserRule.decision(for: BrowserEvidence(attribution), in: list) == expected, "\(signer)")
            // What reads the store back, and what clears it, says the same.
            #expect(list.clearsFarEnd(of: attribution) == !expected.isKept, "\(signer)")
            if place.isInside {
                #expect(list.keepsFarEnds(ofProgramAt: place.path, signing: signed.signing) == expected.isKept)
            }
        }
    }

    /// A program that a browser started from elsewhere has a name of its own, read or not. Under the browser's name it
    /// stands only from before the browser joined the list, and then it has to be known for somebody else's.
    @Test(arguments: signatures)
    func `outside a place an unconfirmed signature costs nothing, but under a browser's own name it does`(
        signed: Signed
    ) throws {
        let list = Self.list(.team("EXAMPLEWEB"))
        let program = FlowProgram(path: Place.elsewhere.path, signing: signed.signing)
        let app = ActorKey(of: Place.elsewhere.actor)
        let itself = AttributedActor.program(path: ObservedString("/opt/example/bin/any"))
        #expect(list.keepsFarEnds(of: program, startedBy: app) == (signed.toTeam != .itsOwn))
        #expect(list.keepsFarEnds(of: program, storedFor: app) == (signed.toTeam == .anothers))
        #expect(list.keepsFarEnds(of: program, storedFor: ActorKey(of: itself)))
        let (old, own) = try (
            Self.attribution(.elsewhere, signed.signing), Self.attribution(.elsewhere, signed.signing, actor: itself)
        )
        #expect(list.clearsFarEnd(of: old) == (signed.toTeam != .anothers))
        #expect(!list.clearsFarEnd(of: own))
    }

    /// What the store refuses is what a place covers, or may. What is known by its signature alone, as what connects
    /// for a web view, is looked for in the store and not refused.
    @Test(arguments: signatures, Place.allCases)
    func `the store refuses what a place covers or may cover, and nothing else`(signed: Signed, place: Place) throws {
        let attribution = try Self.attribution(place, signed.signing)
        for (signer, says) in [(BrowserSigner.team("EXAMPLEWEB"), signed.toTeam), (.macOS, signed.toMacOS)] {
            let isKept = Self.expected(says, place, isVerified: true).isKept
            #expect(Self.list(signer).refusesFarEnd(of: attribution) == !isKept, "\(signer)")
        }
        #expect(Self.list(.notKnown).refusesFarEnd(of: attribution))
        let elsewhere = BrowserList(bundlePaths: [], signatures: [
            BrowserSignature(teamIdentifier: "EXAMPLEWEB", signingIdentifier: "com.example.any", programName: nil),
        ])
        #expect(!elsewhere.refusesFarEnd(of: attribution))
        let mayBeListed = signed.toTeam == .itsOwn || signed.toTeam == .nothing
        #expect(elsewhere.clearsFarEnd(of: attribution) == (mayBeListed || place == .notKnown), "no place is listed")
    }

    /// An agent's session is asked about by itself, whatever program of it connects.
    @Test func `the store refuses nothing of a session for where its programs are`() throws {
        let attribution = try FlowAttribution(
            process: FlowProcess(
                key: Fixture.processKey, path: Place.inside.path, name: .unknown(.notReported),
                signing: Self.made(), parent: .unknown(.notReported), account: .unknown(.notReported)
            ),
            actor: FlowActor(of: .session(Fixture.root), sessionKind: .agent),
            rootProgram: Fixture.rootProgram,
            strength: .observed,
            chainComplete: true,
            rootRunning: .known(true),
            joinFlags: [],
            tool: .subjectItself
        )
        #expect(!Self.list(.team("EXAMPLEWEB")).refusesFarEnd(of: attribution))
    }

    /// An app that no team signed. There the place is all there is to go by, for what the app starts as well.
    @Test(arguments: signatures, Place.allCases)
    func `a place covers everything where nobody can tell who signs there`(signed: Signed, place: Place) throws {
        let attribution = try Self.attribution(place, signed.signing)
        #expect(BrowserRule.decision(for: BrowserEvidence(attribution), in: Self.list(.notKnown)) == .browser)
    }

    /// Every connection that names the app and that may not be told is the browser's to a reader, also of a program
    /// that nobody could read. One of somebody else's never is.
    @Test(arguments: signatures, Place.allCases)
    func `what may not be told of an app on the list is the browser's`(signed: Signed, place: Place) throws {
        let attribution = try Self.attribution(place, signed.signing)
        let isApps = attribution.actor.key.kind == .appBundle
        let isKnown: Bool = switch Self.expected(signed.toTeam, place, isVerified: true) {
        // In the app and named as macOS: it is a browser's, and macOS is none.
        case .browser: place != .insideAlone
        case .mayBeBrowser, .unreadInPlace: isApps
        default: false
        }
        #expect(Self.list(.team("EXAMPLEWEB")).isKnownBrowser(attribution) == isKnown)
    }

    /// One app was at a place after another, or changed its signer, or its signature could not be read the first time.
    @Test func `a place with two signers covers what either signed`() throws {
        let one = Self.list(.team("EXAMPLEWEB"))
        let both = one.union(Self.list(.team("EXAMPLETEAM")))
        let planted = try Self.attribution(.inside, Self.made(team: "EXAMPLETEAM"))
        let third = try Self.attribution(.inside, Self.made(team: "EXAMPLETM3"))
        #expect(!one.clearsFarEnd(of: planted))
        #expect(both.clearsFarEnd(of: planted))
        #expect(try both.clearsFarEnd(of: Self.attribution(.inside, Self.made())))
        #expect(!both.clearsFarEnd(of: third))
        #expect(both.union(Self.list(.notKnown)).clearsFarEnd(of: third))
    }

    /// Another browser's place inside the one, or around it, covers its own programs all the same.
    @Test func `of two places that hold a program either may cover it`() throws {
        let inner = BrowserList(
            bundlePaths: [ObservedString(Self.app + "/Contents/Helpers")], signer: .team("EXAMPLETEAM"), signatures: []
        )
        let list = Self.list(.team("EXAMPLEWEB")).union(inner)
        for (team, isBrowsers) in [("EXAMPLEWEB", true), ("EXAMPLETEAM", true), ("EXAMPLETM3", false)] {
            let attribution = try Self.attribution(.inside, Self.made(team: team))
            #expect(list.clearsFarEnd(of: attribution) == isBrowsers, "\(team)")
        }
    }

    /// A program that somebody else signed can still be a listed one, wherever it is: another browser inside the app,
    /// or what connects for the web pages it shows.
    @Test func `a listed signature counts in a place of another signer`() throws {
        let web = BrowserSignature(teamIdentifier: nil, signingIdentifier: "com.example.any", programName: "any")
        let list = BrowserList(bundlePaths: [ObservedString(Self.app)], signer: .team("EXAMPLEWEB"), signatures: [web])
        for place in Place.allCases where place != .notKnown {
            let attribution = try Self.attribution(place, Self.made(team: nil))
            #expect(BrowserRule.decision(for: BrowserEvidence(attribution), in: list) == .browser, "\(place)")
        }
    }

    @Test func `a place prints nothing of its path`() throws {
        let app = try #require(BrowserApp(MadeApps.app("Orbit", "com.example.orbit")))
        for value in [BrowserPlace(app), BrowserPlaces([BrowserPlace(app)])] as [Any] {
            for form in RedactionTests.printed(value) {
                #expect(!form.contains("Orbit") && !form.contains("Applications") && !form.contains("EXAMPLE"))
            }
        }
    }
}

extension BrowserPlaceRuleTests {
    /// Signatures that name neither signer, and that the check did not confirm. Of the browser's own file, while it is
    /// written over, each kind of name can be read (`HoledSignatureTests` in SightSampling).
    private static let unconfirmed: [Signed] = {
        let names: [(String, team: String?)] = [
            // What is read of a program with a bad certificate part, and of one of Safari's that isn't valid.
            ("nobody", nil),
            ("another team", "EXAMPLETEAM"),
            // The browser's own team with a hole: its beginning, nothing, a part of the identifier, an older byte.
            ("the team's first letter", "E"), ("the team but for its last letter", "EXAMPLEWE"), ("an empty text", ""),
            ("a part of the identifier", "ample.any"), ("the team with another first letter", "4XAMPLEWEB"),
        ]
        let read = names.flatMap { name, team in
            [("not valid", SignatureValidity.invalid), ("not checked", .notChecked)].map { word, validity in
                Signed(
                    "one that names \(name), \(word)",
                    .known(MadeProcess.signature("com.example.any", team: team, validity: validity)),
                    team: .notConfirmed, macOS: .notConfirmed
                )
            }
        }
        var noName = SigningIdentity.ofNobody
        noName.validity = .notChecked
        let unnamed = Signed("none that was found", .known(noName), team: .notConfirmed, macOS: .notConfirmed)
        // A file that is written over can say of itself that it was signed ad hoc.
        let adHoc = MadeProcess.signature("com.example.any", team: nil, validity: .invalid, isAdHoc: true)
        let changed = Signed("an ad hoc one, not valid", .known(adHoc), team: .notConfirmed, macOS: .notConfirmed)
        return read + [unnamed, changed]
    }()
}
