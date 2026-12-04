// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// Which app bundle an executable belongs to, from its path alone. Every path here is made up.
struct AppBundleTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let path: String
        let bundle: String?
        let name: String?
        var testDescription: String {
            path
        }
    }

    static let cases: [Case] = [
        Case(
            path: "/Applications/Example.app/Contents/MacOS/Example",
            bundle: "/Applications/Example.app",
            name: "Example"
        ),
        // A helper inside the app belongs to the outermost app.
        Case(
            path: "/Applications/Example.app/Contents/Frameworks/Example Helper.app/Contents/MacOS/Example Helper",
            bundle: "/Applications/Example.app",
            name: "Example"
        ),
        Case(
            path: "/Applications/Example.app/Contents/Library/LoginItems/Agent.app/Contents/MacOS/Agent",
            bundle: "/Applications/Example.app",
            name: "Example"
        ),
        Case(
            path: "/Applications/Example.APP/Contents/MacOS/Example",
            bundle: "/Applications/Example.APP",
            name: "Example"
        ),
        Case(path: "/Applications/Café.app/Contents/MacOS/Café", bundle: "/Applications/Café.app", name: "Café"),
        Case(
            path: "/Users/someone/Apps/Tool.app/Contents/MacOS/Tool",
            bundle: "/Users/someone/Apps/Tool.app",
            name: "Tool"
        ),
        // Not in a bundle.
        Case(path: "/usr/libexec/example-daemon", bundle: nil, name: nil),
        Case(path: "/usr/local/bin/example.app", bundle: nil, name: nil),
        Case(path: "/Applications/.app/Contents/MacOS/Example", bundle: nil, name: nil),
        Case(path: "/Volumes/Backup/Example.app.old/Contents/MacOS/Example", bundle: nil, name: nil),
        Case(
            path: "/Library/Frameworks/Example.framework/Versions/A/XPCServices/Service.xpc/Contents/MacOS/Service",
            bundle: nil,
            name: nil
        ),
        Case(path: "Applications/Example.app/Contents/MacOS/Example", bundle: nil, name: nil),
        Case(path: "", bundle: nil, name: nil),
    ]

    @Test(arguments: cases) func `the outermost bundle on the path`(_ example: Case) {
        let bundle = AppBundle.containing(executable: ObservedString(example.path))
        #expect(bundle?.path.untrusted == example.bundle)
        #expect(bundle?.name.untrusted == example.name)
    }

    @Test func `a path that was cut short is in no bundle`() {
        let long = "/Applications/Example.app/Contents/MacOS/" + String(repeating: "x", count: ObservedString.byteLimit)
        let path = ObservedString(long)
        #expect(path.isTruncated)
        #expect(AppBundle.containing(executable: path) == nil)
    }
}
