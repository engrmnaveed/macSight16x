// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
import Testing

/// Which paths a list of browsers holds, by bytes and cut only at a slash.
struct BrowserListTests {
    private static func list(_ paths: String...) -> BrowserList {
        BrowserList(bundlePaths: paths.map { ObservedString($0) }, signatures: [])
    }

    @Test(arguments: [
        ("/Applications/Example Browser.app", true),
        ("/Applications/Example Browser.app/", true),
        ("/Applications/Example Browser.app/Contents/MacOS/Example", true),
        ("/Applications/Example Browser.app2", false),
        ("/Applications/Example Browser.ap", false),
        ("/Applications", false),
        ("/applications/example browser.app", false),
        ("Applications/Example Browser.app", false),
        ("", false),
    ]) func `a path is held when it is a bundle or inside one`(path: String, isHeld: Bool) {
        #expect(Self.list("/Applications/Example Browser.app").places.hold(path.utf8) == isHeld)
        #expect(BrowserPlaces.lies(path.utf8, in: Array("/Applications/Example Browser.app".utf8)) == isHeld)
    }

    /// Two spellings of one letter are two paths, as they are to the store's keys.
    @Test func `paths are compared by their bytes`() {
        let list = Self.list("/Applications/Caf\u{E9}.app")
        #expect(list.places.hold("/Applications/Caf\u{E9}.app/Contents".utf8))
        #expect(!list.places.hold("/Applications/Cafe\u{301}.app/Contents".utf8))
    }

    @Test func `a bundle given twice is listed once, a slash at the end dropped`() {
        #expect(Self.list("/Applications/One.app/", "/Applications/One.app") == Self.list("/Applications/One.app"))
        #expect(Self.list("/Applications/One.app") != Self.list("/Applications/Two.app"))
    }

    /// Why an app is on the list is told to a person, so a list that only says that otherwise is another one.
    @Test func `the default browser is held like any app, and told from one the person added`() {
        let one = ObservedString("/Applications/One.app/")
        let list = BrowserList(defaultBrowser: one, bundlePaths: [one], signatures: [])
        #expect(list.places == Self.list("/Applications/One.app").places)
        #expect(list != Self.list("/Applications/One.app"))
        #expect(list == BrowserList(defaultBrowser: one, bundlePaths: [], signatures: []))
        #expect(list.union(Self.list("/Applications/One.app")) == list)
        let none = BrowserList(defaultBrowser: ObservedString("One.app"), bundlePaths: [], signatures: [])
        #expect(none == Self.list())
    }

    /// A list that only knows better who signs there covers other programs, so the store has to be told it.
    @Test func `a list says who signs at a place`() {
        let path = [ObservedString("/Applications/One.app")]
        let signed = BrowserList(bundlePaths: path, signer: .team("EXAMPLETM1"), signatures: [])
        #expect(signed != Self.list("/Applications/One.app"))
        #expect(signed != BrowserList(bundlePaths: path, signer: .macOS, signatures: []))
        #expect(signed.union(signed) == signed)
        #expect(signed.union(Self.list("/Applications/Two.app")) == Self.list("/Applications/Two.app").union(signed))
    }

    /// An app and a program are held by where they are. Nothing else is ever a browser, whatever its key's bytes say.
    @Test func `an actor is held when it is a listed bundle or inside one`() {
        let list = Self.list("/Applications/One.app")
        let inside = ObservedString("/Applications/One.app/Contents/Helpers/Two.app")
        let held: [AttributedActor] = [
            .app(bundlePath: ObservedString("/Applications/One.app")), .app(bundlePath: inside),
            .program(path: inside), .program(path: ObservedString("/Applications/One.app")),
        ]
        #expect(held.allSatisfy { list.holds(ActorKey(of: $0)) })
        let agent = SessionRoot(
            process: Fixture.processKey, agent: AgentKey(rawValue: "/Applications/One.app"), rule: .codeSignature
        )
        let others: [AttributedActor] = [
            .app(bundlePath: ObservedString("/Applications/One.app2")), .program(path: ObservedString("/Applications")),
            .session(agent), .system, .notKnown(.notReported),
        ]
        #expect(!others.contains { list.holds(ActorKey(of: $0)) })
    }

    /// Each would otherwise hold paths it must not: `/` every one.
    @Test func `a path that cannot name a bundle is left out`() {
        let cut = ObservedString("/" + String(repeating: "a", count: ObservedString.byteLimit + 1))
        let paths = ["/", "", "relative.app"].map { ObservedString($0) } + [cut]
        let list = BrowserList(bundlePaths: paths, signatures: [])
        #expect(list == Self.list())
        #expect(!list.places.hold("/anything".utf8))
    }

    @Test func `a list prints none of its paths`() {
        #expect(String(describing: Self.list("/Applications/One.app")) == BrowserList.placeholder)
        #expect(String(reflecting: Self.list("/Applications/One.app")) == BrowserList.placeholder)
    }
}
