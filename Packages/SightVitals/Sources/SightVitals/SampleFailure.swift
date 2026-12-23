// SPDX-License-Identifier: Apache-2.0

/// Why a read of a source returned nothing.
public enum SampleFailure: Error, Sendable, Hashable {
    /// This read did not work. The sampler records a gap and reads again at the next slot.
    case readFailed
    /// What the source reads from has gone. The sampler stops reading it and reports it unavailable, unless it told the
    /// source to let go after this read began: then this is one read that did not work.
    case unavailable(SourceUnavailableReason)
}
