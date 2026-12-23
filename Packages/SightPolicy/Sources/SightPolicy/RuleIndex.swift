// SPDX-License-Identifier: Apache-2.0

/// Whose rules each rule of a table is, so that a flow meets only the rules that may cover it. Each list keeps the
/// table's order, which is the order rules are applied in (`Rule.Precedence`).
struct RuleIndex {
    /// The rules of each session, each agent in a project and each actor, as places among the rules.
    private let named: [TableSubject: [UInt32]]

    /// The rules of an agent in any of its projects, by the agent's place among the actors.
    private let inProjects: [UInt32: [UInt32]]

    /// The rules for every flow whose one entry is on a host or a domain, by the place of its name in the pool.
    private let everyoneByName: [UInt32: [UInt32]]

    /// The other rules for every flow, any of which may match it.
    let everyoneElse: [UInt32]

    init(_ table: TableReader, _ lists: EntryListIndex) {
        var named: [TableSubject: [UInt32]] = [:]
        var inProjects: [UInt32: [UInt32]] = [:]
        var everyoneByName: [UInt32: [UInt32]] = [:]
        var everyoneElse: [UInt32] = []
        for (rule, record) in table.rules.enumerated() {
            let place = UInt32(rule)
            switch record.subject {
            case .session, .actor:
                named[record.subject, default: []].append(place)
            case let .agentInProject(agent, _):
                named[record.subject, default: []].append(place)
                inProjects[agent, default: []].append(place)
            case .everyone:
                let names = lists.names(lists.place(ofRule: rule))
                if names.count == 1, record.counts.addresses == 0, record.counts.groups == 0 {
                    everyoneByName[table.nameEntries[names.lowerBound].name, default: []].append(place)
                } else {
                    everyoneElse.append(place)
                }
            }
        }
        self.named = named
        self.inProjects = inProjects
        self.everyoneByName = everyoneByName
        self.everyoneElse = everyoneElse
    }

    /// The rules whose subject is exactly this session, agent in a project or actor.
    func rules(for subject: TableSubject) -> [UInt32] {
        named[subject] ?? []
    }

    /// The rules for an agent in a project, whichever project it is.
    func rules(inAnyProjectOf agent: UInt32) -> [UInt32] {
        inProjects[agent] ?? []
    }

    /// The rules for every flow whose one entry is on the host or the domain at this place of the pool.
    func everyone(on name: UInt32) -> [UInt32] {
        everyoneByName[name] ?? []
    }
}
