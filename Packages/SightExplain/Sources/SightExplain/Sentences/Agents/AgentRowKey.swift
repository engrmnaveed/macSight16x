// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of a row of the Agents list (B6, F3): its state line, its project, its totals and its exposure, and the
/// Apps and macOS rows' (`WordsKey` says how they are looked up). "sent 3.4 MB" is `SummaryKey.sent`, "macOS" is
/// `ActorPhraseKey.macOS`, and the state alone ("Working", "Idle", "Running") is `AgentStatusKey`'s group word, each
/// one key wherever it is shown.
///
/// Words from the copy guide or a frame say so; the rest are proposals, listed in `docs/engineering/views.md` §14.1.
enum AgentRowKey: WordsKey {
    /// "Working for 50 min" (B6).
    case workingFor
    /// "Working for at least 50 min". Proposal: Sight saw the run only after it began.
    case workingForAtLeast
    /// "Idle 14 min" (F3).
    case idleFor
    /// "Idle at least 22 min". Proposal: the quiet began before what Sight saw of it.
    case idleForAtLeast
    /// "Idle 22 min · active 1 h 35 min today" (B6).
    case idleActiveToday
    /// "Idle at least 22 min · active 1 h 35 min today". Proposal.
    case idleAtLeastActiveToday
    /// "Idle 22 min · active at least 1 h 35 min today". Proposal (the lead's ruling F6 on the review): Sight saw only
    /// part of the time it was active today.
    case idleActiveAtLeastToday
    /// "Idle at least 22 min · active at least 1 h 35 min today". Proposal (F6).
    case idleAtLeastActiveAtLeastToday
    /// "Running for 50 min". Proposal (the lead's ruling Q23 on M2-12): neither working nor idle can be told.
    case runningFor
    /// "Running for at least 50 min". Proposal.
    case runningForAtLeast
    /// "Always on · 19 days" (B6).
    case alwaysOnFor
    /// "Always on · at least 19 days". Proposal.
    case alwaysOnForAtLeast
    /// "Always on". Proposal: a bot with no length to say.
    case alwaysOn
    /// "Last active 03:10" (F3).
    case lastActive
    /// "acme-api in work": a project and the parent folder that tells it from another of the same name. Proposal.
    case projectIn
    /// "acme-api in your home folder". Proposal.
    case projectInHomeFolder
    /// "No project": it works in no project, such as a home folder. Proposal.
    case noProject
    /// "Project not known". Proposal.
    case projectNotKnown
    /// "No readable name": a project with nothing readable left (copy guide §5).
    case noReadableName
    /// "acme-api · Inside Terminal" (copy guide §3): where an agent works, and what it runs inside.
    case projectInside
    /// "14 services, 2 new". Part of B6's "14 services, 2 new · sent 3.4 MB".
    case servicesNew
    /// "1 service, 1 new". Proposal.
    case serviceNew
    /// "6 services". Part of B6's "6 services · sent 1.1 MB".
    case services
    /// "1 service". Proposal.
    case service
    /// "2 addresses": places with no name, which are not counted as services. Proposal.
    case addresses
    /// "1 address". Proposal.
    case address
    /// "14 services, 2 new, and 2 addresses". Proposal. With no new service it is `JoinPhrase.twoNames`: "3 services
    /// and 2 addresses".
    case newAndAddresses
    /// "6 services · sent 1.1 MB" (B6).
    case withSent
    /// "Sent 1.1 MB": what was sent, with no count of services before it. Proposal.
    case sentAlone
    /// "5 online now". Part of B6's "5 online now · 17 services · sent 5.2 MB".
    case onlineNow
    /// "5 online now · 17 services · sent 5.2 MB" (B6). The frame's count is from before decision 98: the sample day
    /// has 9, as the copy guide's §8 does.
    case onlineNowAnd
    /// "Apps (12)" (B6).
    case appsCount
    /// "Apps", with no count to say: the word the copy guide's §8 gives the apps' row.
    case apps
    /// "Reachable from your network" (B6).
    case reachable
    /// "May be reachable from your network". Proposal: a listener whose reach is not known.
    case mayBeReachable

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .workingFor:
            LocalizedStringResource(
                "Working for \(first)",
                comment: "An agent's state in the Agents list. The argument is how long, such as '50 min'."
            )
        case .workingForAtLeast:
            LocalizedStringResource(
                "Working for at least \(first)",
                comment: "An agent's state, seen only after it began. The argument is how long Sight has seen it."
            )
        case .idleFor:
            LocalizedStringResource(
                "Idle \(first)",
                comment: "An agent's state in the Agents list. The argument is how long, such as '22 min'."
            )
        case .idleForAtLeast:
            LocalizedStringResource(
                "Idle at least \(first)",
                comment: "An agent's state, quiet since before Sight saw. The argument is how long Sight saw it quiet."
            )
        case .idleActiveToday:
            LocalizedStringResource(
                "Idle \(first) · active \(second) today",
                comment: "An agent's state. Args: how long it has been idle, how long it was active today."
            )
        case .idleAtLeastActiveToday:
            LocalizedStringResource(
                "Idle at least \(first) · active \(second) today",
                comment: "An agent's state, quiet since before Sight saw. Args: how long idle, how long active today."
            )
        case .idleActiveAtLeastToday:
            LocalizedStringResource(
                "Idle \(first) · active at least \(second) today",
                comment: "An agent's state, part of today unseen. Args: how long idle, how long seen active today."
            )
        case .idleAtLeastActiveAtLeastToday:
            LocalizedStringResource(
                "Idle at least \(first) · active at least \(second) today",
                comment: "An agent's state, both seen in part. Args: how long seen idle, how long seen active today."
            )
        case .runningFor:
            LocalizedStringResource(
                "Running for \(first)",
                comment: "An agent's state, working or waiting not known. The argument is how long, such as '50 min'."
            )
        case .runningForAtLeast:
            LocalizedStringResource(
                "Running for at least \(first)",
                comment: "An agent's state, seen only after it began. The argument is how long Sight has seen it."
            )
        case .alwaysOnFor:
            LocalizedStringResource(
                "Always on · \(first)",
                comment: "A bot's state in the Agents list. The argument is how long it has run, such as '19 days'."
            )
        case .alwaysOnForAtLeast:
            LocalizedStringResource(
                "Always on · at least \(first)",
                comment: "A bot's state, seen only after it began. The argument is how long Sight has seen it."
            )
        case .alwaysOn:
            LocalizedStringResource("Always on", comment: "A bot's state in the Agents list, with no length known.")
        case .lastActive:
            LocalizedStringResource(
                "Last active \(first)",
                comment: "When an agent or bot was last active. The argument is a time, such as '03:10' or '3 min ago'."
            )
        case .projectIn:
            LocalizedStringResource(
                "\(first) in \(second)",
                comment: "A project and the folder it is in, to tell it from another. Args: project, then folder."
            )
        case .projectInHomeFolder:
            LocalizedStringResource(
                "\(first) in your home folder",
                comment: "A project directly in the home folder, to tell it from another. The argument is the project."
            )
        case .noProject:
            LocalizedStringResource("No project", comment: "An agent's project: it works in no project.")
        case .projectNotKnown:
            LocalizedStringResource("Project not known", comment: "An agent's project: where it works can't be read.")
        case .noReadableName:
            LocalizedStringResource("No readable name", comment: "A project whose name has nothing readable left.")
        case .projectInside:
            LocalizedStringResource(
                "\(first) · Inside \(second)",
                comment: "Where an agent works. Args: its project ('acme-api'), then the app it runs in ('Terminal')."
            )
        case .servicesNew:
            LocalizedStringResource(
                "\(first) services, \(second) new",
                comment: "What a row talked to today. Args: how many services, how many of them new (or 'at least 2')."
            )
        case .serviceNew:
            LocalizedStringResource(
                "\(first) service, \(second) new",
                comment: "What a row talked to today: one service, and it was new. Args: 1, and 1."
            )
        case .services:
            LocalizedStringResource(
                "\(first) services",
                comment: "What a row talked to today. The argument is how many services."
            )
        case .service:
            LocalizedStringResource(
                "\(first) service",
                comment: "What a row talked to today: one service. The argument is 1."
            )
        case .addresses:
            LocalizedStringResource(
                "\(first) addresses",
                comment: "What a row talked to today that has no name, only an address. The argument is how many."
            )
        case .address:
            LocalizedStringResource(
                "\(first) address",
                comment: "What a row talked to today that has no name: one address. The argument is 1."
            )
        case .newAndAddresses:
            LocalizedStringResource(
                "\(first), and \(second)",
                comment: "What a row talked to today. Args: its services ('14 services, 2 new'), then '2 addresses'."
            )
        case .withSent:
            LocalizedStringResource(
                "\(first) · sent \(second)",
                comment: "A row's totals. Args: what it talked to ('6 services'), then '1 MB' or 'at least 1 MB'."
            )
        case .sentAlone:
            LocalizedStringResource(
                "Sent \(first)",
                comment: "A row's totals with no services counted: what it sent, '1 MB' or 'at least 1 MB'."
            )
        case .onlineNow:
            LocalizedStringResource(
                "\(first) online now",
                comment: "The Apps row: how many apps are online now. The argument is the count, or 'At least 5'."
            )
        case .onlineNowAnd:
            LocalizedStringResource(
                "\(first) online now · \(second)",
                comment: "The Apps row. Args: how many apps are online now (or 'At least 5'), then their totals."
            )
        case .appsCount:
            LocalizedStringResource(
                "Apps (\(first))",
                comment: "The Apps row's title. The argument is how many apps were online today, or 'at least 12'."
            )
        case .apps:
            LocalizedStringResource("Apps", comment: "The Apps row's title, with no count known.")
        case .reachable:
            LocalizedStringResource(
                "Reachable from your network",
                comment: "Something a row listens on accepts connections from any device on the network."
            )
        case .mayBeReachable:
            LocalizedStringResource(
                "May be reachable from your network",
                comment: "Something a row listens on accepts connections, from how far is not known."
            )
        }
    }
}
