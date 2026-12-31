// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
@testable import SightStore

/// A made-up program that is in a listed browser's app or was started by it, by whom it was signed as far as anyone
/// read. The browser has a known signer, so each is judged by its own signature (store.md §15.9).
enum PlaceProgram: Int, CaseIterable {
    /// In the app: the browser's own, one that nobody read, and one that somebody else signed and put there.
    case own = 1, unread, planted
    /// Put there too, and read, but with no signature that was confirmed: one that is not valid and names no team, one
    /// of which the check gave no answer and that names none either, as with a bad certificate part, and one that names
    /// another team and is not valid.
    case nobodys, unanswered, broken
    /// Put there too, and signed by nobody, by the kernel's word.
    case unsigned
    /// Elsewhere: an updater that the browser's team signed, a tool that somebody else did, one that nobody read, and
    /// one whose signature is not valid.
    case updater, tool, toolUnread, toolBroken

    /// What a connection of it is stored for.
    enum Name: CaseIterable {
        /// The browser's app, as the session seam says of each of them.
        case app
        /// The program itself, by its path, as the pipeline says of one that is not the browser's.
        case itself
        /// macOS, as the seam says of one that nothing ties to the app.
        case system
    }

    static let app = "/Applications/Browser.app"

    static let browsers = BrowserList(
        bundlePaths: [ObservedString(app)], signer: .team("BROWSERTEAM"), signatures: []
    )

    var path: String {
        switch self {
        case .own: Self.app + "/Contents/MacOS/Browser"
        case .unread: Self.app + "/Contents/Helpers/unread"
        case .planted: Self.app + "/Contents/Helpers/planted"
        case .nobodys: Self.app + "/Contents/Helpers/nobodys"
        case .unanswered: Self.app + "/Contents/Helpers/unanswered"
        case .unsigned: Self.app + "/Contents/Helpers/unsigned"
        case .broken: Self.app + "/Contents/Helpers/broken"
        case .updater: "/Library/Example/updater"
        case .tool: "/opt/example/bin/tool"
        case .toolUnread: "/opt/example/bin/unread"
        case .toolBroken: "/opt/example/bin/broken"
        }
    }

    var signing: SigningIdentity? {
        switch self {
        case .own: Made.signing("com.example.browser", team: "BROWSERTEAM")
        case .updater: Made.signing("com.example.updater", team: "BROWSERTEAM")
        case .planted, .tool: Made.signing("com.example.tool")
        case .nobodys: Made.signing("com.example.tool", team: nil, validity: .invalid)
        case .unanswered: Made.signing("com.example.tool", team: nil, validity: .notChecked)
        case .unsigned: .ofNobody
        case .broken, .toolBroken: Made.signing("com.example.tool", validity: .invalid)
        case .unread, .toolUnread: nil
        }
    }

    /// Those in the app of which something was read and nothing confirmed.
    static let unconfirmed = [nobodys, unanswered, broken]

    /// Whether where it connected may be stored under a name. In the app that is only for what is known to be somebody
    /// else's, and so it is for whatever stands under the app's name.
    func isKept(as name: Name) -> Bool {
        switch self {
        case .planted, .unsigned, .tool: true
        case .own, .unread, .nobodys, .unanswered, .broken: false
        case .updater, .toolUnread, .toolBroken: name != .app
        }
    }

    func process(_ pid: Int32) throws -> FlowProcess {
        try FlowProcess(
            key: Made.processKey(pid),
            path: .known(ObservedString(path)),
            name: .known(ObservedString("example")),
            signing: signing.map { .known($0) } ?? .unknown(.notReported),
            parent: .unknown(.notReported),
            account: .known(.person)
        )
    }

    func attribution(as name: Name, _ pid: Int32, joinFlags: JoinFlags = []) throws -> FlowAttribution {
        let actor: AttributedActor = switch name {
        case .app: .app(bundlePath: ObservedString(Self.app))
        case .itself: .program(path: ObservedString(path))
        case .system: .system
        }
        return try Made.attribution(of: actor, process: process(pid), joinFlags: joinFlags)
    }
}
