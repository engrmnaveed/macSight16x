// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

// Where a program's app bundle is, found from its path alone. Each case runs a made-up program under launchd,
// so the only thing that can name an app is the program's own path.

struct AppBundleTests {
    static func actor(ofProgramAt path: String) -> AttributedActor {
        var tree = Tree()
        let key = tree.add(600, at: 40, parent: Tree.launchd, .team(path, id: "com.example.tool", team: "EXAMPLETM9"))
        return Fixture.resolve(key, in: tree).actor
    }

    @Test(arguments: [
        ("/Applications/Example Tool.app/Contents/MacOS/Example Tool", "/Applications/Example Tool.app"),
        ("/Applications/Example Tool.APP/Contents/MacOS/Example Tool", "/Applications/Example Tool.APP"),
        ("/Applications/Example Tool.aPp/Contents/MacOS/Example Tool", "/Applications/Example Tool.aPp"),
        (
            "/Applications/Example Editor.app/Contents/Frameworks/Example Helper.app/Contents/MacOS/Example Helper",
            "/Applications/Example Editor.app"
        ),
        ("/Applications/Example.app/Wrapper/Example.app/Example", "/Applications/Example.app"),
        ("/Users/Shared/Ëxample Tööl.app/Contents/MacOS/Example", "/Users/Shared/Ëxample Tööl.app"),
    ])
    func `a program inside bundles is the outermost one, in whatever letter case`(path: String, bundle: String) {
        #expect(Self.actor(ofProgramAt: path) == Fixture.app(bundle))
        #expect(OwnProgram.bundle(ofProgramAt: ObservedString(path)) == ObservedString(bundle))
        #expect(OwnProgram.isInApp(programAt: ObservedString(path)))
    }

    @Test(arguments: [
        // The program itself is named like a bundle, with nothing inside it.
        "/opt/example/bin/Tool.app",
        // A trailing slash adds nothing inside.
        "/Applications/Example Tool.app/",
        // No name before the suffix.
        "/opt/example/.app/bin/tool",
        // The suffix is not at the end of the name.
        "/opt/example/Tool.app.d/bin/tool",
        "/opt/example/Tool.appx/bin/tool",
        "/opt/example/Toolapp/bin/tool",
        // Not an absolute path.
        "Example Tool.app/Contents/MacOS/Example Tool",
        // A path that climbs, stays put or has an empty component is not a location to name.
        "/Applications//Example Tool.app/Contents/MacOS/Example Tool",
        "/Applications/Example Tool.app//Contents/MacOS/Example Tool",
        "/Applications/Example Tool.app/../../opt/example/bin/tool",
        "/Applications/./Example Tool.app/Contents/MacOS/Example Tool",
    ])
    func `a path that names no bundle is only a program`(path: String) {
        #expect(Self.actor(ofProgramAt: path) == .program(path: ObservedString(path)))
        #expect(OwnProgram.bundle(ofProgramAt: ObservedString(path)) == nil)
        #expect(!OwnProgram.isInApp(programAt: ObservedString(path)))
    }

    @Test func `the bundle is cut from the path as observed, which may itself have been cut`() {
        let long = "/opt/" + String(repeating: "a", count: ObservedString.byteLimit) + "/Example.app/Contents/MacOS/x"

        // The observed path stops inside the long folder name, so no bundle is left in it.
        #expect(Self.actor(ofProgramAt: long) == .program(path: ObservedString(long)))
    }
}
