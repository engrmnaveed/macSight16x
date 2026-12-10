// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// Rule 4 (decision #60 e): the host app is named by its bundle folder's name, without its extension, as untrusted
// text, and shown only through the display function for observed names. The walk that finds the host and the app's raw
// name (`HostApp.find(above:in:)`, `appName`) are the core's, and its tests cover them: what is a bundle, the outermost
// one, letter case of the extension, a name that is `.` or `..`, a path that climbs. These tests cover what Sessions
// adds: the text a screen may show. The tests give paths that exist nowhere, since nothing is read.

@Suite("The name of a session's host to show")
struct HostAppDisplayNameTests {
    private static func app(at bundle: String, program: String? = nil) -> HostApp {
        .app(
            SessionFixture.hostProcess(40, path: program.map { .known(ObservedString($0)) } ?? .unknown(.notReported)),
            bundlePath: ObservedString(bundle)
        )
    }

    private static func program(at path: Observed<ObservedString>) -> HostApp {
        .program(SessionFixture.hostProcess(40, path: path))
    }

    private static func name(ofBundleAt bundle: String) -> String? {
        app(at: bundle).displayName
    }

    // An app host.

    @Test(arguments: [
        ("/Applications/Example Terminal.app", "Example Terminal"),
        ("/System/Applications/Utilities/Example Terminal.app", "Example Terminal"),
        ("/Applications/Example Editor.APP", "Example Editor"),
        ("/Applications/Example.v2.app", "Example.v2"),
        ("/Applications/Éxample 项目.app", "Éxample 项目"),
        // Any folder can be named like an app, so the name says only what the folder is called.
        ("/private/var/folders/aa/bbbb/T/Example Terminal.app", "Example Terminal"),
        ("/tmp/payload/Example Terminal.app", "Example Terminal"),
    ])
    func `an app host is named by its bundle folder's name`(bundle: String, name: String) {
        #expect(Self.name(ofBundleAt: bundle) == name)
    }

    @Test(arguments: [
        // A line break, a control character, a direction override or a zero-width space, as the display function
        // shows it.
        ("/Applications/Ex\nample.app", "Ex ample"),
        ("/Applications/Ex\u{1B}[0mample.app", "Ex[0mample"),
        ("/Applications/Example\u{202E}ppa.app", "Exampleppa"),
        ("/Applications/Exa\u{200B}mple.app", "Example"),
        ("/opt/example/Ex\nam\u{0}ple.app", "Ex ample"),
        // Names that read as path components are text to show, never a path to follow.
        ("/opt/example/..app", "."),
        ("/opt/example/...app", ".."),
    ])
    func `the name goes through the display function for observed names`(bundle: String, name: String) {
        #expect(Self.name(ofBundleAt: bundle) == name)
    }

    @Test(arguments: [
        "/Applications/\u{200B}.app", "/Applications/ \u{2800}.app", "/opt/example/ .app", "/opt/example/\u{202E}.app",
    ])
    func `a bundle folder with nothing readable in its name gives no name`(bundle: String) {
        #expect(Self.name(ofBundleAt: bundle) == nil)
    }

    @Test func `an app host is named by its bundle, never by the program inside it`() {
        let host = Self.app(
            at: "/Applications/Example Terminal.app",
            program: "/Applications/Example Terminal.app/Contents/MacOS/example-shell-helper"
        )

        #expect(host.displayName == "Example Terminal")
    }

    @Test func `a name of the longest size is given whole`() {
        let long = String(repeating: "n", count: ObservedString.byteLimit - "/.app".utf8.count)

        #expect(Self.name(ofBundleAt: "/\(long).app") == long)
    }

    @Test func `a bundle path that was cut gives no name`() {
        let cut = ObservedString("/Applications/" + String(repeating: "a", count: ObservedString.byteLimit) + ".app")

        #expect(cut.isTruncated)
        #expect(HostApp.app(SessionFixture.hostProcess(40), bundlePath: cut).displayName == nil)
    }

    @Test func `a bundle path that was cut gives no name even where the cut leaves it ending in .app`() {
        let name = String(
            repeating: "a",
            count: ObservedString.byteLimit - "/Applications/".utf8.count - ".app".utf8.count
        )
        let cut = ObservedString("/Applications/\(name).app/Contents/MacOS/example")

        #expect(cut.isTruncated)
        #expect(cut.untrusted.hasSuffix(".app"))
        #expect(HostApp.app(SessionFixture.hostProcess(40), bundlePath: cut).displayName == nil)
    }

    // A program host.

    @Test func `a program host is named by its file's name`() {
        #expect(Self.program(at: .known(ObservedString("/opt/example/bin/mux"))).displayName == "mux")
        #expect(Self.program(at: .known(ObservedString("/opt/example/bin/m\nux"))).displayName == "m ux")
        #expect(Self.program(at: .known(ObservedString("mux"))).displayName == "mux")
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
        #expect(Self.program(at: path).displayName == nil)
    }

    @Test func `a program host's path that was cut gives no name`() {
        let cut = ObservedString("/opt/" + String(repeating: "a", count: ObservedString.byteLimit))

        #expect(cut.isTruncated)
        #expect(Self.program(at: .known(cut)).displayName == nil)
    }

    // The two that name no program and no app.

    @Test(arguments: [
        HostApp.launchd,
        .notKnown(.parentGone),
        .notKnown(.depthLimit),
        .notKnown(.parentUnknown(.notReported)),
    ])
    func `a host that is no app and no program has no name to show`(host: HostApp) {
        #expect(host.displayName == nil)
    }

    @Test func `no part of a host prints the bundle or the path`() {
        let hosts: [HostApp] = [
            Self.app(at: "/Applications/Canary-Q7Z.app", program: "/Applications/Canary-Q7Z.app/Contents/MacOS/canary"),
            Self.program(at: .known(ObservedString("/opt/canary-q7z/bin/mux"))),
        ]
        for host in hosts {
            for text in ProjectFixture.representations(of: host) {
                #expect(!text.localizedCaseInsensitiveContains("canary"))
            }
        }
    }
}
