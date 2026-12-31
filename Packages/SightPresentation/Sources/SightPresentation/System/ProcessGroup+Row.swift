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
        case .app: app.map { .known($0.name) } ?? .unknown(.notReported)
        case let .process(key): processes[key]?.name ?? .unknown(.notReported)
        }
    }
}
