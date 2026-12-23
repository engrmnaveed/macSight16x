// SPDX-License-Identifier: Apache-2.0

/// Whose rules each rule of a table is, so that a flow meets only the rules that may cover it. Each list keeps the
/// table's order, which is the order rules are applied in (`Rule.Precedence`).
struct RuleIndex {
    /// The rules of each session, each agent in a project and each actor, as places among the rules.
    private let named: [TableSubject: [UInt32]]

    /// The rules of an agent in any of its projects, by the agent's place among the actors.
    private let inProjects: [UInt32: [UInt32]]

    /// The rules for every flow.
    let everyone: [UInt32]

    init(_ rules: [TableRule]) {
        var named: [TableSubject: [UInt32]] = [:]
        var inProjects: [UInt32: [UInt32]] = [:]
        var everyone: [UInt32] = []
        for (place, rule) in rules.enumerated() {
            let place = UInt32(place)
            switch rule.subject {
            case .session, .actor:
                named[rule.subject, default: []].append(place)
            case let .agentInProject(agent, _):
                named[rule.subject, default: []].append(place)
                inProjects[agent, default: []].append(place)
            case .everyone:
                everyone.append(place)
            }
        }
        self.named = named
        self.inProjects = inProjects
        self.everyone = everyone
    }

    /// The rules whose subject is exactly this one.
    func rules(for subject: TableSubject) -> [UInt32] {
        subject == .everyone ? everyone : named[subject] ?? []
    }

    /// The rules for an agent in a project, whichever project it is.
    func rules(inAnyProjectOf agent: UInt32) -> [UInt32] {
        inProjects[agent] ?? []
    }
}
