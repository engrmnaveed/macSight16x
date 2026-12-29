// SPDX-License-Identifier: Apache-2.0

import SightExplain

/// What the lines, the window and an uninstall ask of the model.
public extension UpdateModel {
    /// The newer release that is known to be out and can be installed on this Mac, or `nil`.
    var newer: UpdateRelease? {
        guard let answer, answer.newest.isNewer(than: setup.running) else { return nil }
        return answer.newest
    }

    /// Where an update is, as far as an uninstall needs to know. A check, and a release that is only offered, are
    /// nothing that has to be cancelled.
    var uninstallStage: UninstallUpdateStage {
        switch session {
        case .none, .checking, .ending: .nothing
        case let .offered(offer): offer.isReady ? .canBeCancelled : .nothing
        case .working(_, .downloading), .working(_, .unpacking): .canBeCancelled
        case .working(_, .installing): .beingInstalled
        }
    }
}
