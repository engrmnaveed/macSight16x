// SPDX-License-Identifier: Apache-2.0

import S3Shared

/// The truth file, ready to ask.
struct TruthIndex {
    struct Owner: Equatable {
        var group: TrafficGroup
        var process: UInt32
    }

    private var owners: [EndKey: Owner] = [:]
    /// The lab's processes, and those of them whose connections the truth does not list, with their group.
    private var processes: Set<UInt32> = []
    private var unlisted: [UInt32: TrafficGroup] = [:]
    private(set) var ends: [(key: EndKey, owner: Owner)] = []

    init(_ truth: Truth) {
        for process in truth.processes {
            processes.insert(UInt32(bitPattern: process.process))
            if process.group == .load {
                unlisted[UInt32(bitPattern: process.process)] = .load
            }
        }
        for end in truth.endpoints {
            guard let remote = Address(end.remoteAddress) else {
                continue
            }
            let key = EndKey(
                transport: end.transport, localPort: end.localPort, remotePort: end.remotePort, remote: remote
            )
            let owner = Owner(group: end.group, process: UInt32(bitPattern: end.process))
            owners[key] = owner
            ends.append((key, owner))
        }
    }

    /// Whether a process number is one of the lab's. A Mac uses such numbers again, but not within a run's minutes.
    func isOfLab(_ process: UInt32) -> Bool {
        processes.contains(process)
    }

    /// How many processes the lab had.
    var processCount: Int {
        processes.count
    }

    /// The group of a process whose connections the truth does not list.
    func unlistedGroup(of process: UInt32) -> TrafficGroup? {
        unlisted[process]
    }

    /// Which process of the lab had the end of the connection the packet was seen at: the source's for a packet sent,
    /// the destination's for one received. Without a direction, either end.
    func owner(of flow: FlowKey) -> (end: EndKey, owner: Owner)? {
        let ends: [EndKey] = switch flow.direction {
        case .sent: [flow.sourceEnd]
        case .received: [flow.destinationEnd]
        case .notStated: [flow.sourceEnd, flow.destinationEnd]
        }
        return ends.lazy.compactMap { end in owners[end].map { (end, $0) } }.first
    }

    /// Whether a label's process is right for a packet of the flow. Without a direction, either end's process is.
    func isRight(_ process: UInt32, for flow: FlowKey, owner: Owner) -> Bool {
        if process == owner.process {
            return true
        }
        return flow.direction == .notStated && owners[flow.destinationEnd]?.process == process
    }
}

/// Compares the flows of a run with the truth.
struct Comparison {
    /// The right and wrong labels of one source, on one flow or on one connection's end.
    private struct Score {
        var right: UInt64 = 0
        var wrong: UInt64 = 0
    }

    /// What was seen of one connection's end, over all its flows.
    private struct End {
        var hasOpening = false
        /// One for each `LabelSource`, at its `column`.
        var scores = InlineArray<6, Score>(repeating: Score())
    }

    private typealias Judge = (LabelSource, inout GroupLabelRecord) -> Void

    private let truth: TruthIndex
    private var groups: [TrafficGroup: GroupRecord] = [:]
    private var others = OthersRecord()
    /// The same by the second way of naming programs.
    private var ownGroups: [TrafficGroup: OwnGroupRecord] = [:]
    private var ownLoad: [Direction: OwnFlowsRecord] = [:]
    private var ownOthers = OwnOthersRecord()

    init(_ truth: TruthIndex, _ table: FlowTable) {
        self.truth = truth
        // The flows are gone through twice, not copied: whether a packet is tied to its program depends on every flow
        // of its connection's end.
        var seen: [EndKey: End] = [:]
        for (flow, facts) in table.flows {
            guard let (end, owner) = truth.owner(of: flow) else {
                continue
            }
            if facts.openings > 0 {
                seen[end, default: End()].hasOpening = true
            }
            for source in LabelSource.allCases {
                let score = Self.score(source, of: facts, on: flow, owner, truth)
                seen[end, default: End()].scores[source.column].right += score.right
                seen[end, default: End()].scores[source.column].wrong += score.wrong
            }
        }
        countEnds(seen)
        others.packetsNotFollowed = table.packetsNotFollowed
        for (flow, facts) in table.flows {
            guard let (end, owner) = truth.owner(of: flow) else {
                addUnlisted(flow, facts)
                addUnlistedByOwn(flow, facts)
                continue
            }
            let scores = (seen[end] ?? End()).scores
            let judge: Judge = { source, record in
                let score = Self.score(source, of: facts, on: flow, owner, truth)
                record.right += score.right
                record.wrong += score.wrong
                let whole = scores[source.column]
                record.tied += whole.right > 0 && whole.wrong == 0 ? facts.packets : 0
            }
            add(flow, facts, to: owner.group, judge: judge)
            var own = ownGroups[owner.group] ?? OwnGroupRecord(group: owner.group)
            own.openingsNotNamed += UInt64(facts.openingsNotNamed)
            Self.addLabels(LabelSource.own, flow, facts, to: &own.labels, judge: judge)
            ownGroups[owner.group] = own
        }
    }

    /// How often a source named the right program in a flow, and another one.
    private static func score(
        _ source: LabelSource, of facts: Flow, on flow: FlowKey, _ owner: TruthIndex.Owner, _ truth: TruthIndex
    ) -> Score {
        let counts = facts.labels[source.column]
        let right = counts.naming { truth.isRight($0, for: flow, owner: owner) }
        return Score(right: right, wrong: counts.total - right)
    }

    /// Puts the comparison into a report, the groups in the order of `TrafficGroup.allCases`.
    func fill(_ report: inout TallyReport) {
        report.groups = TrafficGroup.allCases.compactMap { groups[$0] }
        report.others = others
        report.ownLabels.groups = TrafficGroup.allCases.compactMap { ownGroups[$0] }
        report.ownLabels.load = Direction.allCases.compactMap { ownLoad[$0] }
        report.ownLabels.others = ownOthers
    }

    private mutating func countEnds(_ seen: [EndKey: End]) {
        for (end, owner) in truth.ends {
            groups[owner.group, default: GroupRecord(group: owner.group)].ends += 1
            groups[owner.group]?.endsSeen += seen[end] == nil ? 0 : 1
            groups[owner.group]?.openingsSeen += seen[end]?.hasOpening == true ? 1 : 0
        }
    }

    /// A flow the truth does not list, by the second way: `networkQuality`'s, or one the options tie to the lab.
    private mutating func addUnlistedByOwn(_ flow: FlowKey, _ facts: Flow) {
        let first = facts.labels[LabelSource.ownFirst.column]
        let together = facts.labels[LabelSource.ownTogether.column]
        guard together.naming({ truth.unlistedGroup(of: $0) == .load }) == 0 else {
            var load = ownLoad[flow.direction] ?? OwnFlowsRecord(direction: flow.direction)
            load.packets += facts.packets
            load.bytes += facts.bytes
            if flow.transport == .tcp {
                load.flows += 1
                load.flowsWithMissingBytes += facts.sequence.missingBytes > 0 ? 1 : 0
                load.missingBytes += facts.sequence.missingBytes
                load.holesOpened += facts.sequence.holesOpened
            }
            ownLoad[flow.direction] = load
            return
        }
        let ofLab = first.naming(truth.isOfLab)
        ownOthers.labOnUnlisted += ofLab
        ownOthers.labNamedOtherNumber += ofLab == 0 ? UInt64(first.labNamed) : 0
        let carried = facts.labels[LabelSource.ownSecond.column].naming(truth.isOfLab)
        ownOthers.carriedForLab += carried
        ownOthers.carriedForLabNameLookups += flow.sourcePort == 53 || flow.destinationPort == 53 ? carried : 0
    }

    /// A flow the truth does not list: `networkQuality`'s, known by its process, or none of the lab's.
    private mutating func addUnlisted(_ flow: FlowKey, _ facts: Flow) {
        var namesLab: UInt64 = 0
        var namesOther: UInt64 = 0
        for source in LabelSource.published {
            let counts = facts.labels[source.column]
            if counts.naming({ truth.unlistedGroup(of: $0) == .load }) > 0 {
                // The process is what says that the flow is the group's, so its labels cannot be checked against it.
                add(flow, facts, to: .load) { _, _ in }
                return
            }
            let ofLab = counts.naming(truth.isOfLab)
            namesLab = max(namesLab, ofLab)
            namesOther = max(namesOther, counts.total - ofLab)
        }
        others.flows += 1
        others.packets += facts.packets
        if flow.transport == .tcp {
            others.tcpFlows += 1
            others.tcpBytes += facts.bytes
            others.missingBytes += facts.sequence.missingBytes
        }
        guard namesLab > 0, namesOther > 0 else {
            others.namedLabOnly += namesLab
            return
        }
        others.carriedForLab += namesLab
        if flow.sourcePort == 53 || flow.destinationPort == 53 {
            others.carriedForLabNameLookups += namesLab
        }
    }

    /// Adds a flow to its group, and calls `judge` with each published source to count its right and wrong labels.
    private mutating func add(_ flow: FlowKey, _ facts: Flow, to group: TrafficGroup, judge: Judge) {
        var record = groups[group] ?? GroupRecord(group: group)
        record.packets += facts.packets
        record.bytes += facts.bytes
        if flow.transport == .tcp {
            record.flows += 1
            record.flowsWithMissingBytes += facts.sequence.missingBytes > 0 ? 1 : 0
            record.missingBytes += facts.sequence.missingBytes
            record.holesOpened += facts.sequence.holesOpened
            record.repeats += facts.sequence.repeats
            record.restarts += facts.sequence.restarts
        }
        Self.addLabels(LabelSource.published, flow, facts, to: &record.labels, judge: judge)
        groups[group] = record
    }

    /// Adds a flow to the rows of its direction, one for each of `sources`.
    private static func addLabels(
        _ sources: [LabelSource], _ flow: FlowKey, _ facts: Flow, to rows: inout [GroupLabelRecord], judge: Judge
    ) {
        for source in sources {
            let place = rows.firstIndex { $0.source == source && $0.direction == flow.direction }
            var row = place.map { rows[$0] } ?? GroupLabelRecord(source: source, direction: flow.direction)
            row.packets += facts.packets
            row.labNamed += UInt64(facts.labels[source.column].labNamed)
            judge(source, &row)
            if let place {
                rows[place] = row
            } else {
                // The flows are gone through in no fixed order. A report's rows have one, so that two can be compared.
                let later = rows.firstIndex { rank(row) < rank($0) }
                rows.insert(row, at: later ?? rows.endIndex)
            }
        }
    }

    /// A row's place in a report: by direction, then by source.
    private static func rank(_ row: GroupLabelRecord) -> Int {
        let direction = Direction.allCases.firstIndex(of: row.direction) ?? 0
        return direction * LabelSource.allCases.count + row.source.column
    }
}
