// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightUI
import SightVitals

/// Both System and the dropdowns identify and name a row from its group, even when it has only one member.
extension ProcessGroup {
    var rowID: ProcessList.RowID {
        switch id {
        case .macOS: .macOS
        case let .app(path): .app(path)
        case let .process(key): .process(key)
        }
    }

    func rowName(in processes: [ProcessKey: ProcessUsage]) -> Observed<ObservedString> {
        switch id {
        case .macOS: .known(ObservedString(Sentence.macOSTitle.text))
        case .app: app.map { .known(SentenceName.vitalsName($0.name)) } ?? .unknown(.notReported)
        case let .process(key): processes[key]?.listName ?? .unknown(.notReported)
        }
    }

    /// Rank all members but prepare names only for the four that can appear. Unknown figures sort last.
    func members(
        in processes: [ProcessKey: ProcessUsage],
        by figure: (ProcessUsage) -> Observed<Double>
    ) -> (shown: ArraySlice<ProcessUsage>, more: Int) {
        guard rowID.isGroup else { return ([], 0) }
        func known(_ process: ProcessUsage) -> Double? {
            guard case let .known(value) = figure(process), value.isFinite else { return nil }
            return value
        }
        let ordered = self.processes.compactMap { processes[$0] }.sorted { first, second in
            switch (known(first), known(second)) {
            case let (one?, other?) where one != other: one > other
            case (.some, nil): true
            case (nil, .some): false
            default: (first.key.pid, first.key.startMicroseconds) < (second.key.pid, second.key.startMicroseconds)
            }
        }
        let shown = ordered.prefix(ProcessList.maximumMembers)
        return (shown, ordered.count - shown.count)
    }
}

extension ProcessUsage {
    var listName: Observed<ObservedString> {
        name.map(SentenceName.vitalsName)
    }
}
