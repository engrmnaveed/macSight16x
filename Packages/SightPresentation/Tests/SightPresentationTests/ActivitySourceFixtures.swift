// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation

/// For the tests that are not about whose processes a day covers (`ActivityCoversTests` is). The app has no such way to
/// make a source: there each source says it.
extension ActivitySource {
    /// A source that sees every account's connections, as the guide's sample day does.
    init(
        inputs: @escaping @Sendable (Date) -> [BurstGrouper.Input],
        sessionStarts: @escaping @Sendable (Date) -> [SessionStart] = { _ in [] },
        sensitiveReads: @escaping @Sendable (Date) -> [SensitiveRead] = { _ in [] }
    ) {
        self.init(
            isOwnProcessesOnly: false, inputs: inputs, sessionStarts: sessionStarts, sensitiveReads: sensitiveReads
        )
    }
}
