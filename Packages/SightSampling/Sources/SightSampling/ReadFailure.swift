// SPDX-License-Identifier: Apache-2.0

/// Why a reader behind one of the sampling provider's seams could not read something.
///
/// Every seam says, in its result, what it could not read and why, so the provider can tell "nothing there" from
/// "not allowed to look" and claim nothing it did not see.
public enum ReadFailure: String, Error, Sendable, Hashable, CaseIterable {
    /// The system said no: the thing is there, but this process may not read it (for example `EPERM`).
    case refused

    /// The thing is gone: the process exited, or the descriptor was closed, before it could be read (for example
    /// `ESRCH`).
    case gone

    /// The system has no such call, or the call does not apply to this thing, on this Mac.
    case notSupported

    /// The check did not answer in time. Nothing was learned about the signature.
    case timedOut
}
