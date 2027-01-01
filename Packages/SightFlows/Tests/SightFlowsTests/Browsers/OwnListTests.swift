// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
import Testing

/// Sight's own list in use: what the bundled file makes a browser, and what it does not (`../decisions.md` #175).
///
/// The list here is made from the bundled files alone, with no default browser and no app that the person added.
@Suite("Sight's own list of browsers in use")
struct OwnListTests {
    private static func list() throws -> BrowserList {
        try BrowserList(own: [], defaultBrowser: [], added: [], signaturesOf: BundledListsTests.pair())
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
        // It is macOS's to all appearances, or itself where nothing says what started it, or it connects for an app.
        let app = ObservedString("/Applications/Example Mail.app")
        let actors: [AttributedActor] = [.system, .program(path: ObservedString(service)), .app(bundlePath: app)]
        for actor in actors {
            let attribution = try Self.attribution(actor, at: service, Self.signature(name, team: nil))
            #expect(list.clearsFarEnd(of: attribution))
            #expect(!list.isKnownBrowser(attribution))
            #expect(list.isWebView(attribution))
            let unread = try Self.attribution(actor, at: service, .unknown(.notReported))
            #expect(!list.isWebView(unread))
        }
    }

    /// The other side of it: a listed browser's own program is one, macOS's own browser among them.
    @Test func `every program of a listed browser is called one, and nothing else on the list is`() throws {
        let list = try Self.list()
        for entry in try BundledListsTests.ownList().entries {
            for program in entry.programs {
                let path = "/opt/example/program"
                let signing = Self.signature(program.signingIdentifier.untrusted, team: program.team?.untrusted)
                let attribution = try Self.attribution(.program(path: ObservedString(path)), at: path, signing)
                #expect(list.isKnownBrowser(attribution) == (entry.kind == .browser), "\(entry.name.untrusted)")
                #expect(list.isWebView(attribution) == (entry.kind == .webViews))
            }
        }
    }

    /// An app and all that it can say of itself. That it opens web links is one more such thing, and nothing takes it:
    /// a list is given the signatures of the bundled file, the default browser and what the person added.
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
