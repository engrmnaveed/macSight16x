// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
import Testing

/// Sight's own list in use: what the bundled file makes a browser, and what it does not (`../decisions.md` #175).
///
/// The list here is the one the app has on a Mac whose default browser is one of the seven and whose person added no
/// app: it is made from the bundled files and no bundle.
@Suite("Sight's own list of browsers in use")
struct OwnListTests {
    private static func list() throws -> BrowserList {
        try BrowserList(bundlePaths: [], signaturesOf: BundledListsTests.pair())
    }

    private static func signature(
        _ identifier: String, team: String?, isAdHoc: Bool = false
    ) -> FlowFact<SigningIdentity> {
        .known(MadeProcess.signature(identifier, team: team, isPlatformBinary: team == nil, isAdHoc: isAdHoc))
    }

    private static func path(_ text: String) -> FlowFact<ObservedString> {
        .known(ObservedString(text))
    }

    @Test func `every program of the list is a browser's by its signature, wherever it is`() throws {
        let list = try Self.list()
        let listed = try BundledListsTests.ownList().signatures

        #expect(!listed.isEmpty)
        for program in listed {
            let signing = Self.signature(program.signingIdentifier, team: program.teamIdentifier)
            #expect(
                !list.keepsFarEnds(ofProgramAt: Self.path("/opt/example/program"), signing: signing),
                "\(program.signingIdentifier)"
            )
        }
    }

    /// While a signature is still to be read only a listed file name holds a program back. A listed program with no
    /// name would hold back every other one.
    @Test func `a program whose signature is not read is held back under a listed file name alone`() throws {
        let list = try Self.list()
        let unread = FlowFact<SigningIdentity>.unknown(.notReported)

        for program in try BundledListsTests.ownList().signatures {
            let name = try #require(program.programName)
            #expect(!list.keepsFarEnds(ofProgramAt: Self.path("/opt/example/" + name), signing: unread), "\(name)")
        }
        #expect(list.keepsFarEnds(ofProgramAt: Self.path("/opt/example/program"), signing: unread))
    }

    /// The process that connects for web pages was read at two places, with one signature: beside Safari and beside an
    /// app that is no browser. Neither the place nor the signature says for which app it connects.
    @Test(arguments: ["Incoming/OS", "OS"])
    func `what connects for web pages keeps no far end, and is called no browser`(_ place: String) throws {
        let list = try Self.list()
        let name = "com.apple.WebKit.Networking"
        let service = "/System/Volumes/Preboot/Cryptexes/\(place)/System/Library/Frameworks/WebKit.framework"
            + "/Versions/A/XPCServices/\(name).xpc/Contents/MacOS/\(name)"
        let attribution = try Self.attribution(.system, at: service, Self.signature(name, team: nil))

        #expect(list.clearsFarEnd(of: attribution))
        #expect(!list.isKnownBrowser(attribution))
    }

    /// An app and all that it can say of itself. That it opens web links is one more such thing, and nothing takes it:
    /// the list has signatures from the bundled file, and as bundles only the default browser and what the person
    /// added, of which there is none here.
    struct Claimant: Sendable, CustomTestStringConvertible {
        let testDescription: String
        var bundle = "/Applications/Example Links.app"
        var file = "Example Links"
        var identifier = "com.example.links"
        var team = "EXAMPLETM1"
        var isAdHoc = false
    }

    static let claimants = [
        Claimant(testDescription: "an app that registered itself as able to open web links"),
        Claimant(
            testDescription: "one that has a listed browser's name too",
            bundle: "/Applications/Example/Google Chrome.app", file: "Google Chrome"
        ),
        Claimant(testDescription: "one that has a listed identifier too", identifier: "com.google.Chrome"),
        Claimant(
            testDescription: "one that signed itself with a listed team and identifier",
            identifier: "com.google.Chrome", team: "EQHXZ8M8AV", isAdHoc: true
        ),
        Claimant(
            testDescription: "another app of a listed browser's maker",
            identifier: "com.microsoft.VSCode", team: "UBF8T346G9"
        ),
    ]

    @Test(arguments: claimants)
    func `an app is no browser for Sight by what it says of itself`(_ app: Claimant) throws {
        let list = try Self.list()
        let program = app.bundle + "/Contents/MacOS/" + app.file
        let signing = Self.signature(app.identifier, team: app.team, isAdHoc: app.isAdHoc)
        let attribution = try Self.attribution(.app(bundlePath: ObservedString(app.bundle)), at: program, signing)

        #expect(list.keepsFarEnds(ofProgramAt: Self.path(program), signing: signing))
        #expect(!list.clearsFarEnd(of: attribution))
        #expect(!list.isKnownBrowser(attribution))
        // Nor is its session one's, where the person called it an agent.
        let root = SessionRoot(process: Fixture.rootKey, agent: MadeSession.toldKey, rule: .codeSignature)
        let session = FlowRootProgram(session: root, path: Self.path(program), signing: signing)
        #expect(list.standing(of: session) == .notABrowser)
    }

    private static func attribution(
        _ actor: AttributedActor, at path: String, _ signing: FlowFact<SigningIdentity>
    ) throws -> FlowAttribution {
        try FlowAttribution(
            process: FlowProcess(
                key: Fixture.processKey,
                path: Self.path(path),
                name: .unknown(.notReported),
                signing: signing,
                parent: .unknown(.notReported),
                account: .known(.person)
            ),
            actor: FlowActor(of: actor, sessionKind: nil),
            rootProgram: nil,
            strength: .observed,
            chainComplete: nil,
            rootRunning: nil,
            joinFlags: [],
            tool: .subjectItself
        )
    }
}
