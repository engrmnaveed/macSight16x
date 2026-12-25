// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain

extension SessionStart {
    /// The start of a session that a source saw begin.
    init(subject: Subject, project: Observed<ObservedString>, start: Date) throws(InputRefusal) {
        try self.init(subject: subject, project: project, start: start, isToTheSecond: true)
    }
}
