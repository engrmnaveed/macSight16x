// SPDX-License-Identifier: Apache-2.0

/// Why a source cannot read anything on this Mac.
public enum SourceUnavailableReason: String, Sendable, Codable, Hashable, CaseIterable {
    /// The hardware is not there, such as a battery on a desktop Mac or fans on a Mac without them.
    case hardwareAbsent
    /// The system interface the source reads is not on this Mac or this version of macOS.
    case interfaceMissing
}
