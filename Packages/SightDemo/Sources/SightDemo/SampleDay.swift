// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// The copy guide's sample day (`docs/design/copy-guide.md` §8), as fixture tables.
///
/// Every time in the tables is a count of seconds from midnight of the sample day, and "now" is 10:02. The
/// tables hold no dates: `DemoScenario` places them on the day of the `now` it is given.
///
/// Rules the tables keep:
/// - Names of actors, projects, processes, services and hosts come from the copy guide. The tools it does not
///   name come from the frames: git, psql and pytest from B8, and aider's git and pytest from C5. The shell
///   aider ran, zsh, is in neither; it is macOS's own. Where the guide names a service without a host (Gmail,
///   Telegram), the host is the one the design frames use. Services the guide counts but does not name are
///   named by their hosts, under reserved `.example` names whose labels say what each is (`sampleHosts`).
/// - No agent fingerprints: no executable paths, signing identities or working folders. Those facts are
///   reported as `notReported`, which the demo capabilities allow.
/// - Addresses are from the ranges reserved for documentation, except this Mac (192.168.1.24) and npm
///   (104.16.3.35), which the guide's packet list gives.
enum SampleDay {
    /// The guide's "now", 10:02.
    static let now = at(10, 2)

    /// When the sample person last looked at the Now page: 09:43, a minute before the oldest of the five lines that
    /// the frame has since then (B1, 18 min ago), and after the hold of 09:40 was answered.
    static let lastLook = at(9, 43)

    /// A clock time on the sample day, as seconds from midnight.
    static func at(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Int {
        hour * 3600 + minute * 60 + second
    }

    /// A moment some whole days before the guide's "now", as seconds from midnight of the sample day.
    static func daysBeforeNow(_ days: Int) -> Int {
        now - days * 86400
    }

    /// The account the person's own processes run as, the first account macOS creates.
    static let personUserID: UInt32 = 501

    /// This Mac's address on the network, from the guide's packet list sample.
    static let thisMac = InternetAddress.ipv4(192, 168, 1, 24)
}

/// The parts the sample processes play. Each is one process in `SampleDay.processRows`.
enum SampleProcess: Hashable {
    case macOS
    case openClaw
    case terminal
    case safari
    case slack
    case mail
    case spotify
    case xcode
    case codex
    case cursor
    /// Claude Code in acme-api, started from Terminal.
    case claudeCode
    /// Claude Code in storefront-web, its second session, started inside Cursor.
    case claudeCodeInCursor
    case npx
    case curl
    /// Another command Claude Code ran in acme-api, numbered from 1 in the order of `SampleDay.commandRows`.
    case command(Int)
    /// aider, the possible agent, and the three programs it started.
    case aider
    case aiderGit
    case aiderPytest
    case aiderShell
}

/// The services the sample connections reach. Each is one destination.
enum SampleService: Hashable {
    case anthropic
    case github
    case npm
    case pypi
    case acmeStaging
    case postgres
    case telemetry
    case notRecognized
    case gmail
    case telegram
    /// A service the copy guide counts but does not name, numbered from 1.
    case sample(Int)
    /// What stands for every place a browser connected, which Sight does not keep (decision 98). No row of traffic
    /// names it: a row says where the connection went, and the day is made with this in a browser's service's place.
    case notKept
}
