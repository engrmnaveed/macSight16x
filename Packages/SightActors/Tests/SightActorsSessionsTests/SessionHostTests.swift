// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// Rule 4 (decision #60 e): the host app is named by its bundle folder's name, without its extension, as untrusted
// text. No file is opened for it: reading an app's own name or icon is decided with the Agents screen (M2-12). The
// tests give paths that exist nowhere, since nothing is read.

@Suite("The name of a session's host app")
struct SessionHostTests {
    private func name(ofBundleAt path: String) -> String? {
        SessionHost.appName(ofBundleAt: ObservedString(path))
    }

    @Test(arguments: [
        ("/Applications/Example Terminal.app", "Example Terminal"),
        ("/System/Applications/Utilities/Example Terminal.app", "Example Terminal"),
        ("/Users/example/Downloads/Example Editor.app", "Example Editor"),
        // The extension in any letter case.
        ("/Applications/Example Editor.APP", "Example Editor"),
        ("/Applications/Example Editor.aPp", "Example Editor"),
        // Only the last extension goes.
        ("/Applications/Example.app.app", "Example.app"),
        ("/Applications/Example.v2.app", "Example.v2"),
        // Any characters, once displayable.
        ("/Applications/Éxample 项目.app", "Éxample 项目"),
        // A relative path still ends in a folder name.
        ("Example.app", "Example"),
    ])
    func `a bundle is named by its folder's name without the extension`(path: String, name: String) {
        #expect(self.name(ofBundleAt: path) == name)
    }

    @Test func `any folder can be named like an app, so the name says only what the folder is called`() {
        // A copy of an app placed anywhere is named for its folder: the name is not an identity.
        #expect(name(ofBundleAt: "/private/var/folders/aa/bbbb/T/Example Terminal.app") == "Example Terminal")
        #expect(name(ofBundleAt: "/tmp/payload/Example Terminal.app") == "Example Terminal")
    }

    @Test(arguments: [
        // A name with a line break, a control character or a direction override is shown as the display function does.
        ("/Applications/Ex\nample.app", "Ex ample"),
        ("/Applications/Ex\u{1B}[0mample.app", "Ex[0mample"),
        ("/Applications/Example\u{202E}ppa.app", "Exampleppa"),
        ("/Applications/Exa\u{200B}mple.app", "Example"),
    ])
    func `the name goes through the display function for observed names`(path: String, name: String) {
        #expect(self.name(ofBundleAt: path) == name)
    }

    @Test(arguments: [
        // Not a bundle folder's name.
        "", "/", "/Applications/Example", "/Applications/Example.application", "/Applications/Example.app.d",
        "/Applications/Example.ap", "/Applications/Example.apps",
        // Nothing before the extension, or nothing but what draws nothing.
        "/Applications/.app", "/Applications/\u{200B}.app", "/Applications/ \u{2800}.app",
        // Nothing after the last slash.
        "/Applications/Example.app/", "/Applications/",
    ])
    func `a path that does not end in a named bundle folder gives no name`(path: String) {
        #expect(name(ofBundleAt: path) == nil)
    }

    @Test func `a bundle path that was cut gives no name`() {
        let cut = ObservedString("/Applications/" + String(repeating: "a", count: ObservedString.byteLimit) + ".app")

        #expect(cut.isTruncated)
        #expect(SessionHost.appName(ofBundleAt: cut) == nil)
    }

    @Test func `a bundle path that was cut gives no name even where the cut leaves it ending in .app`() {
        let name = String(
            repeating: "a",
            count: ObservedString.byteLimit - "/Applications/".utf8.count - ".app".utf8.count
        )
        let cut = ObservedString("/Applications/\(name).app/Contents/MacOS/example")

        #expect(cut.isTruncated)
        #expect(cut.untrusted.hasSuffix(".app"))
        #expect(SessionHost.appName(ofBundleAt: cut) == nil)
    }

    @Test func `a name of the longest size is given whole`() {
        let long = String(repeating: "n", count: ObservedString.byteLimit - "/.app".utf8.count)

        #expect(name(ofBundleAt: "/\(long).app") == long)
    }

    // The four cases a host can be.

    private static let process = SessionFixture.key(40)

    @Test func `an app host is named by its bundle`() {
        let host = SessionHost.app(
            process: Self.process,
            bundle: ObservedString("/Applications/Example Terminal.app"),
            signing: .unknown(.notReported)
        )

        #expect(host.name == "Example Terminal")
    }

    @Test func `a program host is named by its file's name`() {
        #expect(SessionHost.program(process: Self.process, path: .known(ObservedString("/opt/example/bin/mux")))
            .name == "mux")
        #expect(SessionHost.program(process: Self.process, path: .known(ObservedString("/opt/example/bin/m\nux")))
            .name == "m ux")
    }

    @Test(arguments: [
        .known(ObservedString("")),
        .known(ObservedString("/")),
        .known(ObservedString("/opt/example/bin/")),
        .known(ObservedString("/opt/example/bin/\u{200B}")),
        .unknown(.notReported),
        .unknown(.notCovered),
    ] as [Observed<ObservedString>])
    func `a program host with no file name to show has no name`(path: Observed<ObservedString>) {
        #expect(SessionHost.program(process: Self.process, path: path).name == nil)
    }

    @Test func `a program host's path that was cut gives no name`() {
        let cut = ObservedString("/opt/" + String(repeating: "a", count: ObservedString.byteLimit))

        #expect(SessionHost.program(process: Self.process, path: .known(cut)).name == nil)
    }

    @Test(arguments: [
        SessionHost.launchd,
        .notKnown(.parentGone),
        .notKnown(.depthLimit),
        .notKnown(.parentUnknown(.notReported)),
    ])
    func `a host that is no app and no program has no name to show`(host: SessionHost) {
        #expect(host.name == nil)
    }

    @Test func `no part of a host prints the bundle or the path`() {
        let bundle = ObservedString("/Applications/Canary-Q7Z.app")
        let hosts: [SessionHost] = [
            .app(process: Self.process, bundle: bundle, signing: .unknown(.notReported)),
            .program(process: Self.process, path: .known(ObservedString("/opt/canary-q7z/bin/mux"))),
        ]
        for host in hosts {
            for text in ProjectFixture.representations(of: host) {
                #expect(!text.localizedCaseInsensitiveContains("canary-q7z"))
            }
        }
    }
}
