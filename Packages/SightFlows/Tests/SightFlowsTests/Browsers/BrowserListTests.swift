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
        #expect(Self.list("/Applications/Example Browser.app").holds(path.utf8) == isHeld)
    }

    /// Two spellings of one letter are two paths, as they are to the store's keys.
    @Test func `paths are compared by their bytes`() {
        let list = Self.list("/Applications/Caf\u{E9}.app")
        #expect(list.holds("/Applications/Caf\u{E9}.app/Contents".utf8))
        #expect(!list.holds("/Applications/Cafe\u{301}.app/Contents".utf8))
    }

    @Test func `a bundle given twice is listed once, a slash at the end dropped`() {
        #expect(Self.list("/Applications/One.app/", "/Applications/One.app") == Self.list("/Applications/One.app"))
        #expect(Self.list("/Applications/One.app") != Self.list("/Applications/Two.app"))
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
        #expect(!list.holds("/anything".utf8))
    }

    @Test func `a list prints none of its paths`() {
        #expect(String(describing: Self.list("/Applications/One.app")) == BrowserList.placeholder)
        #expect(String(reflecting: Self.list("/Applications/One.app")) == BrowserList.placeholder)
    }
}
