// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
@testable import SightStore

/// A made-up program that connects: where it is, and who signed it as far as anyone read.
enum MadeProgram: CaseIterable {
    /// A listed browser's helper, outside the browser's own bundle.
    case helper
    /// A copy of the helper under another name, its signature read and not read.
    case copy, copyUnread
    /// Another program, later at the same path as the copy.
    case successor
    /// Programs that are no browser's.
    case tool, toolUnread
    /// One that nobody read, whose file has the helper's name.
    case namesake

    /// The list that knows the browser by where its app is, and its helper by its signature.
    static let browsers = BrowserList(
        bundlePaths: [ObservedString("/Applications/Browser.app")],
        signatures: [BrowserSignature(
            teamIdentifier: "BROWSERTEAM", signingIdentifier: "com.example.browser.helper",
            programName: "browser-helper"
        )]
    )

    var path: String {
        switch self {
        case .helper: "/Library/Example/browser-helper"
        case .copy, .copyUnread, .successor: "/opt/example/bin/copy"
        case .tool, .toolUnread: "/opt/example/bin/tool"
        case .namesake: "/opt/example/other/browser-helper"
        }
    }

    /// Whether its far ends are not kept, once all of these were stored.
    var isBrowsers: Bool {
        switch self {
        case .helper, .copy, .copyUnread, .namesake: true
        case .successor, .tool, .toolUnread: false
        }
    }

    /// Whether its signature was read and is not the browser's team's. In a browser's place whose signer is known, and
    /// under that browser's name, nothing else is told from the browser.
    var isReadAsAnothers: Bool {
        switch self {
        case .successor, .tool: true
        case .helper, .copy, .copyUnread, .toolUnread, .namesake: false
        }
    }

    private var signing: FlowFact<SigningIdentity> {
        switch self {
        case .helper, .copy: Self.signed("com.example.browser.helper", by: "BROWSERTEAM")
        case .successor, .tool: Self.signed("com.example.tool", by: "EXAMPLETEAM")
        case .copyUnread, .toolUnread, .namesake: .unknown(.notReported)
        }
    }

    private static func signed(_ identifier: String, by team: String) -> FlowFact<SigningIdentity> {
        .known(SigningIdentity(
            signingIdentifier: ObservedString(identifier),
            teamIdentifier: ObservedString(team),
            isPlatformBinary: false,
            isAdHoc: false,
            validity: .anchoredToApple
        ))
    }

    func process(_ pid: Int32) throws -> FlowProcess {
        try FlowProcess(
            key: Made.processKey(pid),
            path: .known(ObservedString(path)),
            name: .known(ObservedString("example")),
            signing: signing,
            parent: .unknown(.notReported),
            account: .known(.person)
        )
    }

    /// It connects for macOS, as every program does that is of no app and in no session.
    func forSystem(_ pid: Int32, joinFlags: JoinFlags = []) throws -> FlowAttribution {
        try Made.attribution(of: .system, process: process(pid), joinFlags: joinFlags)
    }
}
