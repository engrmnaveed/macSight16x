// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
import Testing

/// What an app that is not on Sight's own list is known by (store.md §19). Every app is made up.
struct BrowserAppTests {
    private static let place = "/Applications/Example Web.app"
    private static let program = place + "/Contents/MacOS/Example Web"

    private static func signing(
        team: String? = "EXAMPLETM1",
        id: String = "com.example.web",
        _ validity: SignatureValidity = .anchoredToApple,
        platform: Bool = false,
        adHoc: Bool = false
    ) -> SigningIdentity {
        SigningIdentity(
            signingIdentifier: ObservedString(id),
            teamIdentifier: team.map { ObservedString($0) },
            isPlatformBinary: platform,
            isAdHoc: adHoc,
            validity: validity
        )
    }

    private static func app(
        place: String = place,
        name: String = "Example Web",
        program: String = program,
        signing: SigningIdentity? = signing()
    ) -> BrowserApp? {
        BrowserApp(
            place: ObservedString(place), name: ObservedString(name), program: ObservedString(program), signing: signing
        )
    }

    @Test func `an app is known by its place, and by its program's checked signature and file name`() throws {
        let app = try #require(Self.app(place: Self.place + "//"))
        #expect(app.place.untrusted == Self.place, "with no slash at its end")
        #expect(app.name.untrusted == "Example Web")
        #expect(app.signature == BrowserSignature(
            teamIdentifier: "EXAMPLETM1", signingIdentifier: "com.example.web", programName: "Example Web"
        ))
    }

    /// It says that it lies in the bundle, and is another app's program. With its signature the first app would make
    /// the second a browser too, and clear its past.
    @Test(arguments: [
        "/Applications/Example Web.app/../Other.app/Contents/MacOS/Other", "/Applications/Example Web.app/..",
        "/Applications/Example Web.app/Contents/./../../Other.app/Contents/MacOS/Other",
        "/Applications/Example Web.app//..//Other.app/Contents/MacOS/Other",
        // Also where it comes back: text does not say where a `..` leads, since a folder can be a link.
        "/Applications/Example Web.app/Contents/../Contents/MacOS/Example Web",
    ])
    func `a program whose path leads out of the bundle gives the app no signature`(program: String) {
        let app = Self.app(program: program)
        #expect(app?.place.untrusted == Self.place)
        #expect(app?.signature == nil)
    }

    @Test func `paths are compared in their plain form`() {
        let spelled = Self.app(
            place: "//Applications/./Example Web.app/",
            program: "/Applications//Example Web.app/./Contents/MacOS/Example Web"
        )
        #expect(spelled == Self.app())
        #expect(spelled?.signature != nil)
        #expect(Self.app(place: "/Applications/..Example Web.app") != nil, "two points can begin a name")
    }

    @Test(arguments: [
        "", "/", "//", "/.", "Applications/Example Web.app", "/Applications/Example\0Web.app",
        "/Applications/Example Web.app/..", "/Applications/../Example Web.app", "/..",
    ])
    func `a place that names no bundle gives no app`(place: String) {
        #expect(Self.app(place: place) == nil)
        #expect(BrowserApp(storedPlace: place, name: ObservedString("x"), signature: nil) == nil)
    }

    @Test func `a place that was cut, or was stored in another form, gives no app`() {
        #expect(Self.app(place: "/" + String(repeating: "a", count: ObservedString.byteLimit)) == nil)
        for other in [Self.place + "/", "/" + Self.place, "/Applications/./Example Web.app"] {
            #expect(BrowserApp(storedPlace: other, name: ObservedString("x"), signature: nil) == nil)
        }
        #expect(BrowserApp(storedPlace: Self.place, name: ObservedString("x"), signature: nil) != nil)
    }

    /// Anyone can write any name in a signature that was not checked. By one, an app would be taken for another.
    @Test func `a signature that shows nothing is not kept, and the app is known by its place`() {
        let signings = [
            nil, Self.signing(team: nil), Self.signing(adHoc: true), Self.signing(platform: true),
            Self.signing(.notChecked), Self.signing(.invalid), Self.signing(.validWithoutAppleAnchor),
        ]
        for signing in signings {
            let app = Self.app(signing: signing)
            #expect(app?.place.untrusted == Self.place)
            #expect(app?.signature == nil)
        }
        #expect(Self.app(program: "/opt/example/Example Web")?.signature == nil, "no program of the app's")
        #expect(Self.app(program: Self.place + " 2.app/Contents/MacOS/Example Web")?.signature == nil)
    }

    /// It runs whatever it is given, wherever it is. By its signature the app would make a browser of everything that
    /// the same interpreter runs elsewhere.
    @Test(arguments: [("node", "com.example.web"), ("Example Web", "node"), ("Example Web", "python3")])
    func `an app whose program is an interpreter is known by its place alone`(file: String, identifier: String) {
        let app = Self.app(program: Self.place + "/Contents/MacOS/" + file, signing: Self.signing(id: identifier))
        #expect(app?.place.untrusted == Self.place)
        #expect(app?.signature == nil)
    }

    @Test func `two are one only byte for byte`() {
        #expect(Self.app() == Self.app())
        #expect(Self.app(name: "Caf\u{E9}") != Self.app(name: "Cafe\u{301}"))
        #expect(Self.app(signing: nil) != Self.app())
    }

    @Test func `a name that was cut is kept as what is left of it`() {
        let long = String(repeating: "a", count: ObservedString.byteLimit + 1)
        #expect(Self.app(name: long)?.name == ObservedString(String(long.dropLast())))
    }

    @Test func `printing one shows nothing of it`() throws {
        for form in try RedactionTests.printed(#require(Self.app())) {
            #expect(form.contains("<browser app>") && !form.lowercased().contains("example"))
        }
    }
}
