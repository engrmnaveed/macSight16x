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

    @Test func `the store is told each bundle once, by its actor's key, a slash at the end dropped`() {
        let list = Self.list("/Applications/One.app/", "/Applications/One.app", "/Applications/Two.app")
        #expect(list.actorKeys == [
            ActorKey(of: .app(bundlePath: ObservedString("/Applications/One.app"))),
            ActorKey(of: .app(bundlePath: ObservedString("/Applications/Two.app"))),
        ])
    }

    /// Each would otherwise hold paths it must not: `/` every one.
    @Test func `a path that cannot name a bundle is left out`() {
        let cut = ObservedString("/" + String(repeating: "a", count: ObservedString.byteLimit + 1))
        let paths = ["/", "", "relative.app"].map { ObservedString($0) } + [cut]
        let list = BrowserList(bundlePaths: paths, signatures: [])
        #expect(list.actorKeys.isEmpty)
        #expect(!list.holds("/anything".utf8))
    }

    @Test func `a list prints none of its paths`() {
        #expect(String(describing: Self.list("/Applications/One.app")) == BrowserList.placeholder)
        #expect(String(reflecting: Self.list("/Applications/One.app")) == BrowserList.placeholder)
    }
}
