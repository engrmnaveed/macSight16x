// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightUI

extension AgentRow {
    /// An agent's or a bot's row: its name over its state, and its project with what it runs inside, its totals and how
    /// far it can be reached from, each only when there is something to say. A bot has no project (B6), so its totals
    /// take the first line. Where Sight treats it as a browser, its totals count connections and no places, and the row
    /// says why.
    ///
    /// It gives no scope and no trend: a scope waits on the piece that makes scopes (the lead's rulings Q12 and Q14 on
    /// M2-12).
    init(
        _ listed: ListedRun, id: Identity, isTreatedAsBrowser: Bool, now: Date, context: SentenceContext
    ) {
        let isBot = listed.run.subject.isBot
        self.init(
            id: id,
            kind: isBot ? .bot : .agent,
            name: AgentWords(.agentName(listed.run, context: context)),
            state: AgentWords(.agentState(listed.run, now: now, context: context)),
            project: isBot ? nil : AgentWords(.agentPlace(listed.run, context: context)),
            totals: listed.totals.flatMap { Sentence.serviceTotals($0, context: context) }.map(AgentWords.init),
            unkept: isTreatedAsBrowser
                ? AgentWords(.treatedAsBrowser(listed.run.subject, context: context)) : nil,
            sent: listed.totals.flatMap { Sentence.sentToday($0, context: context) }.map(AgentWords.init),
            exposure: Sentence.agentReach(listed.run).map(AgentWords.init)
        )
    }

    /// A possible agent's row: its program's name and what Sight saw of it. It is never called an agent, and has no
    /// session, no totals and no accent (ruling Q22).
    init(_ evidence: PossibleAgentEvidence, id: Identity, context: SentenceContext) {
        self.init(
            id: id,
            kind: .possibleAgent,
            name: AgentWords(.possibleAgentName(evidence, context: context)),
            state: AgentWords(.possibleAgentCaption(evidence))
        )
    }
}
