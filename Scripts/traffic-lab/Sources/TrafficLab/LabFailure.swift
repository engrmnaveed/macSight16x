// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What ended a run before there was anything to compare. The texts are the lab's own.
enum LabFailure: Error, Sendable, Hashable {
    /// Something the lab needs could not be made.
    case notMade(String)
    /// Something of the lab's did not come within the time that ends a hang.
    case notInTime(String)
    /// Sight did not do what it always should, within the time that ends a hang. The lab ran: this is what it found.
    case sightDidNot(String)

    /// What there is to say of an error that ended a run, and the exit status that goes with it. An error of the
    /// system's is told by its number: its text can hold a path, and so the name of a person's folder.
    static func told(_ error: any Error) -> (lines: [String], status: Int32) {
        let why: String
        switch error {
        case let LabFailure.sightDidNot(what):
            return (LabReport.verdict(["Sight did not \(what), in \(LabReport.seconds(LabRun.hangs))"]), 1)
        case let LabFailure.notMade(what):
            why = "\(what) could not be made"
        case let LabFailure.notInTime(what):
            why = "\(what) did not come in time"
        case let failure as LabChild.Failure:
            why = "\(failure.call) failed, error \(failure.number)"
        case let failure as Loopback.Failure:
            why = "\(failure.call) failed, error \(failure.number)"
        default:
            let error = error as NSError
            why = "\(error.domain), error \(error.code)"
        }
        return (["The lab could not run: \(why)."], 3)
    }
}
