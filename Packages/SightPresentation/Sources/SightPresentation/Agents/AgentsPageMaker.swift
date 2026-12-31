// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightUI

/// Makes the Agents section's page from what one read of its source gave (views.md §14.5): which of F3's states it is,
/// and the words of each. It decides nothing about an agent: what runs, in which order and with which figures is
/// `ListedRun`'s and `ActorsToday`'s, and every word is `SightExplain`'s.
struct AgentsPageMaker {
    /// A session going on, with its row's identity, and whether Sight treats its program as a browser and so keeps none
    /// of its places (`AgentsReading.isTreatedAsBrowser(_:)`).
    struct Row {
        let run: ListedRun
        let id: AgentRow.Identity
        let isTreatedAsBrowser: Bool
    }

    /// A possible agent, with its row's identity.
    struct Program {
        let evidence: PossibleAgentEvidence
        let id: AgentRow.Identity
    }

    /// An app, or another account's program, with its entry's identity.
    struct App {
        let actor: ActorToday
        let id: UInt64
    }

    /// An app with an agent inside, and why it has the mark.
    struct MarkedApp {
        let app: App
        let mark: AgentsInside.Mark
    }

    /// The sessions going on, in the list's order.
    let rows: [Row]
    let possible: [Program]
    /// The apps with an agent inside, which are not among `apps`.
    let marked: [MarkedApp]
    /// The rest of the person's apps, then other accounts' programs.
    let apps: [App]
    let appsSummary: AppsSummary?
    let macOS: ServiceTotals?
    /// All that applies of the reading (`AgentsReading.notices(_:)`): that there is no agent is one of them.
    let notices: Set<AgentsNotice>
    let recognizesBots: Bool
    /// How many sessions were left out because their parts cannot be right. With any, no words claim a whole list.
    let leftOut: Int
    /// What the page lacks of the day's connections (`Sentence.connectionsLacking(_:context:)`), or `nil` for nothing.
    /// Where they are not shown, that is why no row has a figure. Where they were read less far than the page's moment,
    /// or not every one could be read, its figures are the least there may have been, and a possible agent, which only
    /// a connection to a model provider brings onto the list, may be missing. So every page that lists says it, and so
    /// do "No agents found." and "No agents found in your account.", which are claims as well (the lead's ruling).
    let lacks: Sentence?
    /// The moment every length of time ends at: how far the source's streams were read, which may be behind the clock
    /// (`Watermark.readThrough`).
    let now: Date
    let isOffline: Bool
    let context: SentenceContext
    var warning: String?

    /// The page: the crowded form past `AgentsPage.crowdedAbove` agents and bots, the list for fewer, and with none
    /// the words for that.
    func page() -> AgentsPage {
        if let warning, rows.isEmpty {
            return .unavailable(AgentsUnavailable(title: warning))
        }
        guard !rows.isEmpty || !possible.isEmpty else { return nothingListed() }
        return AgentsPage.isCrowded(rowCount: rows.count) ? .crowd(crowd()) : .list(list())
    }

    // MARK: - The list (B6)

    private func list() -> AgentsList {
        let agents = rows.filter { !$0.isBot }
        let bots = rows.filter(\.isBot)
        let status = Sentence.agentsStatus(rows.map(\.run.run), context: context)
            ?? Sentence.possibleAgentsStatus(possible.count, context: context)
        return AgentsList(
            status: warning == nil ? status?.text ?? "" : "",
            agents: agents.map(row),
            possibleAgents: possible.map(row),
            bots: bots.map(row),
            marked: markedApps(),
            others: others(),
            footnote: warning == nil ? closingLine()?.text : nil,
            notice: warning ?? Sentence.agentsNotices(noticesUnderRows, lacks: lacks)?.text,
            rest: rest(agents: agents, bots: bots)?.text,
            isOffline: isOffline
        )
    }

    /// The line that closes the list. With no bot in the list of agents it says so, in place of an empty Bots group
    /// (ruling Q23). With one row and nothing that could not be read, it says that the list is whole (F3, Very little):
    /// not while some of the connections are not there, since a possible agent is found by one. Neither where the list
    /// of agents could not be read: its notice says that nothing is recognized.
    private func closingLine() -> Sentence? {
        guard !notices.contains(.registryRefused) else { return nil }
        guard recognizesBots else { return .noBotsRecognized }
        // That no agent runs, over a possible agent alone, takes nothing from the list.
        let isWhole = notices.subtracting([.empty]).isEmpty && leftOut == 0 && lacks == nil
        return isWhole && rows.count + possible.count == 1 ? .agentsListComplete : nil
    }

    /// The words for the rows the view does not draw: it draws the agents, then the possible agents, then the bots, to
    /// its bound. They say when a possible agent, or a row that can be reached from another device, is among them.
    private func rest(agents: [Row], bots: [Row]) -> Sentence? {
        let limit = AgentsPage.rowsShown
        let left = max(0, limit - agents.count)
        return Sentence.rowsNotShown(
            runs: (agents.dropFirst(limit) + bots.dropFirst(max(0, left - possible.count))).map(\.run.run),
            possibleAgents: possible.dropFirst(left).map(\.evidence),
            context: context
        )
    }

    // MARK: - The crowded form (F3, Very much)

    /// Every agent and bot, by what it is doing, and the possible agents as a group of their own. No search filters it
    /// yet, so every group and the count above are whole.
    private func crowd() -> AgentsCrowd {
        let groups = AgentGroup.allCases.map { group in
            crowdGroup(group.title, rows.filter { $0.run.group == group }.map(row))
        }
        return AgentsCrowd(
            count: warning == nil
                ? Sentence.agentsMatched(rows.count, of: rows.count, context: context)?.text ?? "" : "",
            groups: groups + [crowdGroup(.possibleAgentsTitle, possible.map(row))],
            notice: warning ?? Sentence.agentsNotices(
                noticesUnderRows,
                lacks: lacks,
                recognizesBots: recognizesBots || notices.contains(.registryRefused)
            )?.text,
            isOffline: isOffline
        )
    }

    private func crowdGroup(_ title: Sentence, _ rows: [AgentRow]) -> AgentsCrowd.Group {
        AgentsCrowd.Group(
            title: title.text,
            count: warning == nil
                ? Sentence.agentsShown(rows.count, of: rows.count, context: context)?.text ?? "" : "",
            rows: rows
        )
    }

    // MARK: - Nothing listed

    /// The page with no agent, bot or possible agent: the one notice that claims least stands in place of the rows
    /// (`AgentsNotice.shown(_:listsRows:)`), over the apps and macOS when there are any, and alone otherwise, with
    /// what may stand under it: first what the page lacks of the day's connections (`lacks`). "No agents found." is a
    /// claim, and so is that none was found in the person's account, so neither ever stands without that line where
    /// there is one. When sessions were left out, it never says that no agent was found; nor does it by itself, where
    /// no notice says anything.
    private func nothingListed() -> AgentsPage {
        let applying = leftOut > 0 ? notices.union([.notVisibleYet]) : notices
        let shown = AgentsNotice.shown(applying, listsRows: false).map(\.notice)
        let notice = shown.first ?? .notVisibleYet
        let (marked, others) = (markedApps(), others())
        let hasNoApp = marked == nil && others.isEmpty
        if notice != .empty, hasNoApp {
            return .unavailable(AgentsUnavailable(notice, lacks: lacks))
        }
        return .list(AgentsList(
            status: (marked == nil ? notice.heading : notice.headingOverMarkedApps).text,
            marked: marked,
            others: others,
            // With nothing at all the view draws F3's Empty, which has both sentences.
            footnote: hasNoApp ? nil : notice.detail?.text,
            notice: Sentence.agentsNotices(Array(shown.dropFirst()), lacks: lacks)?.text,
            isOffline: isOffline
        ))
    }

    /// The notices that stand under the rows, in their order.
    private var noticesUnderRows: [AgentsNotice] {
        AgentsNotice.shown(notices, listsRows: true).map(\.notice)
    }

    // MARK: - Everything else

    /// The apps with an agent inside, or `nil` for none.
    private func markedApps() -> AgentsMarkedApps? {
        AgentsMarkedApps(marked.map { marked in
            AgentsMarkedApps.App(
                id: marked.app.id,
                name: AgentWords(.appName(marked.app.actor, context: context)),
                inside: AgentWords(.agentsInside(marked.mark, of: marked.app.actor, context: context)),
                detail: AgentWords(.appDetail(marked.app.actor, context: context))
            )
        }, note: browsersNote(marked.map(\.app)))
    }

    /// The Apps row, which opens to each app, and the macOS row: each only when something of it connected today. Under
    /// apps with an agent inside the first is of the "Other apps".
    private func others() -> [AgentsGroup] {
        var groups: [AgentsGroup] = []
        if !apps.isEmpty {
            let title: Sentence = marked.isEmpty
                ? .appsTitle(appsSummary, context: context) : .otherAppsTitle(appsSummary, context: context)
            groups.append(AgentsGroup(
                kind: .apps,
                title: title.text,
                summary: (appsSummary.flatMap { Sentence.appsTotals($0, context: context) } ?? .onlineToday).text,
                note: browsersNote(apps),
                entries: apps.map { app in
                    AgentsGroup.Entry(
                        id: app.id,
                        name: AgentWords(.appName(app.actor, context: context)),
                        detail: AgentWords(.appDetail(app.actor, context: context))
                    )
                }
            ))
        }
        if let macOS {
            groups.append(AgentsGroup(
                kind: .system,
                title: Sentence.macOSTitle.text,
                summary: (Sentence.macOSTotals(macOS, context: context) ?? .onlineToday).text
            ))
        }
        return groups
    }

    /// The browsers' line, where one of these apps is known to be a browser, or `nil`. An app whose places are not kept
    /// for another reason is not one, and brings no line that names browsers.
    private func browsersNote(_ apps: [App]) -> String? {
        apps.contains(where: \.actor.isBrowser) ? Sentence.browsersNotKept.text : nil
    }

    // MARK: - A row

    private func row(_ row: Row) -> AgentRow {
        AgentRow(row.run, id: row.id, isTreatedAsBrowser: row.isTreatedAsBrowser, now: now, context: context)
    }

    private func row(_ program: Program) -> AgentRow {
        AgentRow(program.evidence, id: program.id, context: context)
    }
}

private extension AgentsPageMaker.Row {
    /// Whether it is a bot's.
    var isBot: Bool {
        run.group == .bots
    }
}

extension AgentsUnavailable {
    /// What the page says when its source could not be read, or did not answer in time (`AgentsFeed.readLimit`).
    static var notRead: AgentsUnavailable {
        AgentsUnavailable(title: Sentence.agentsNotRead.text, detail: Sentence.agentsReadAgain.text)
    }

    /// A notice that stands in place of the whole page. What the day lacks of its connections (`AgentsPageMaker.lacks`)
    /// is said under two of them: that no agent was found in the person's account, which claims as much as "No agents
    /// found.", and that one runs that is not listed, since it can be why. The others claim no list.
    init(_ notice: AgentsNotice, lacks: Sentence? = nil) {
        let note = switch notice {
        case .inAnotherAccount, .notListed: lacks
        default: notice.caption
        }
        self.init(title: notice.heading.text, detail: notice.detail?.text, note: note?.text)
    }
}
