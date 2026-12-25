// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One thing that Sight does not see or cannot do, a section each of "What Sight can't see" (M6-04).
///
/// Every line that spike S7 §1 has under "It cannot show" is one of these, held by a test, and so are the further
/// limits of looking at intervals (`docs/engineering/connections/sampling.md` §4).
enum HelpLimit: Sendable, Hashable, CaseIterable {
    /// The names that programs asked for.
    case names
    /// Sizes, by connection and by app.
    case amounts
    /// What goes over a connection.
    case contents
    /// A connection that is over before the next look.
    case shortConnections
    /// A program that is over before the next look.
    case shortPrograms
    /// The other accounts on this Mac, the ones that many of macOS's own services run in among them. The limit is the
    /// account and not whose program it is: a service of macOS's that runs as the person is seen (S7 §1).
    case otherAccounts
    /// What each app is allowed to do.
    case permissions
    /// Stopping, holding or pausing a connection.
    case stopping
    /// Which side opened a connection.
    case direction
    /// What a proxy or a VPN hides. It is said only once it was tried (`HelpFacts.hasTriedProxiesAndVPNs`).
    case detours
    /// The times when Sight didn't look.
    case timeAway

    static func sections(_ facts: HelpFacts, _ formatter: SightFormatter) -> [HelpSection] {
        let introduction = HelpSection(nil, [.text(Words.introduction, if: facts.looks != nil)])
        return ([introduction] + allCases.map { $0.section(facts, formatter) }).compactMap(\.self)
    }

    /// What is said of it, or `nil` where it is true only of a Sight that looks at connections and this one does not,
    /// or is not known to be true.
    private func section( // swiftlint:disable:this cyclomatic_complexity
        _ facts: HelpFacts, _ formatter: SightFormatter
    ) -> HelpSection? {
        let looks = facts.looks != nil
        return switch self {
        case .names: HelpSection(Words.names, [.text(Words.namesText, if: looks)])
        case .amounts: HelpSection(Words.amounts, [.text(Words.amountsText)])
        case .contents: HelpSection(Words.contents, [.text(Words.contentsText)])
        case .shortConnections: HelpSection(Words.shortConnections, [
                facts.looks.map { .text(Words.shortConnectionsText(formatter.duration($0.interval))) },
            ])
        case .shortPrograms: HelpSection(Words.shortPrograms, [.text(Words.shortProgramsText, if: looks)])
        case .otherAccounts: HelpSection(Words.otherAccounts, [.text(Words.otherAccountsText, if: looks)])
        case .permissions: HelpSection(Words.permissions, [.text(Words.permissionsText)])
        case .stopping: HelpSection(Words.stopping, [.text(looks ? Words.stoppingAndShowing : Words.stoppingText)])
        case .direction: HelpSection(Words.direction, [.text(Words.directionText, if: looks)])
        case .detours: HelpSection(Words.detours, [
                .text(Words.detoursText, if: looks && facts.hasTriedProxiesAndVPNs),
            ])
        case .timeAway: HelpSection(Words.timeAway, [
                .text(Words.timeAwayText, if: looks), .text(Words.nothingSeen, if: looks),
            ])
        }
    }
}

private enum Words {
    static let introduction = String(
        localized: """
        Sight needs no permission. Every few seconds it asks macOS which of your programs are connected, and to which \
        addresses. This page says what it can't see that way.
        """,
        comment: "Help, What Sight can't see: the first sentences."
    )

    static let names = String(localized: "Names", comment: "Help, What Sight can't see: heading, names of servers.")
    static let namesText = String(
        localized: """
        Sight shows the address a program is connected to. It can't see the name the program asked for, such as the \
        name of a website.
        """,
        comment: "Help, What Sight can't see, under “Names”."
    )

    static let amounts = String(
        localized: "Amounts",
        comment: "Help, What Sight can't see: heading, the size of what is sent and received."
    )
    static let amountsText = String(
        localized: """
        Sight can't see the amount sent or received over a connection, or by any one app. Its figures for the \
        network are for the whole Mac.
        """,
        comment: "Help, What Sight can't see, under “Amounts”."
    )

    static let contents = String(
        localized: "What was said",
        comment: "Help, What Sight can't see: heading, what goes over a connection."
    )
    static let contentsText = String(
        localized: "Sight never sees what goes over a connection.",
        comment: "Help, What Sight can't see, under “What was said”."
    )

    static let shortConnections = String(
        localized: "Short connections",
        comment: "Help, What Sight can't see: heading."
    )

    static func shortConnectionsText(_ interval: String) -> String {
        String(
            localized: """
            A connection that opens and closes between two looks isn't seen. Sight looks every \(interval), and every \
            second while a page that lists connections is open. At \(interval), most connections that last only a \
            second are missed.
            """,
            comment: """
            Help, What Sight can't see, under “Short connections”. Both arguments are the same time, as in “5 seconds”.
            """
        )
    }

    static let shortPrograms = String(
        localized: "Short programs",
        comment: "Help, What Sight can't see: heading, programs that run for a moment."
    )
    static let shortProgramsText = String(
        localized: """
        Sight isn't told when a program starts or ends. It finds out at its next look, so a program that comes and \
        goes between two looks isn't seen. The programs that a recognized agent starts are looked at as they start. \
        Even there, a very short one can be missed.
        """,
        comment: "Help, What Sight can't see, under “Short programs”."
    )

    static let otherAccounts = String(
        localized: "Other accounts",
        comment: "Help, What Sight can't see: heading, programs that don't run in the person's own account."
    )
    static let otherAccountsText = String(
        localized: """
        Sight can't see the connections of programs in other accounts on this Mac. Many of macOS's own services run \
        in such accounts. macOS looks up names for programs in a service of its own, so Sight doesn't see those \
        lookups either.
        """,
        comment: "Help, What Sight can't see, under “Other accounts”."
    )

    static let permissions = String(
        localized: "Permissions",
        comment: "Help, What Sight can't see: heading, what apps are allowed to do."
    )
    static let permissionsText = String(
        localized: """
        Sight can't see which permissions your apps have, such as the microphone, your files or control of your Mac.
        """,
        comment: "Help, What Sight can't see, under “Permissions”."
    )

    static let stopping = String(
        localized: "Stopping",
        comment: "Help, What Sight can't see: heading, that the app stops nothing."
    )
    static let stoppingAndShowing = String(
        localized: "Sight can't stop, hold or pause a connection. It only shows it.",
        comment: "Help, What Sight can't see, under “Stopping”."
    )
    static let stoppingText = String(
        localized: "Sight can't stop, hold or pause a connection.",
        comment: "Help, What Sight can't see, under “Stopping”, in a copy that doesn't show connections."
    )

    static let direction = String(
        localized: "Who started it",
        comment: "Help, What Sight can't see: heading, which side opened a connection."
    )
    static let directionText = String(
        localized: "macOS doesn't tell Sight which side opened a connection. Sight works it out, and can be wrong.",
        comment: "Help, What Sight can't see, under “Who started it”."
    )

    static let detours = String(
        localized: "Proxies and VPNs",
        comment: "Help, What Sight can't see: heading."
    )
    static let detoursText = String(
        localized: """
        Behind a proxy, the address Sight shows is the proxy's. A VPN's own connection can be one that Sight doesn't \
        see.
        """,
        comment: "Help, What Sight can't see, under “Proxies and VPNs”."
    )

    static let timeAway = String(
        localized: "Times it didn't look",
        comment: "Help, What Sight can't see: heading, when the app wasn't running."
    )
    static let timeAwayText = String(
        localized: """
        Sight sees nothing while it isn't running, or while your Mac sleeps. It doesn't fill the time in afterwards. \
        It says that it wasn't looking.
        """,
        comment: "Help, What Sight can't see, under “Times it didn't look”."
    )
    static let nothingSeen = String(
        localized: """
        So a page with nothing on it means that Sight saw nothing. It doesn't mean that nothing happened.
        """,
        comment: "Help, What Sight can't see, under “Times it didn't look”: the page's last words."
    )
}
