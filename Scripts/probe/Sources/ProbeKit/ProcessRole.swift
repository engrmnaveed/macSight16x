// SPDX-License-Identifier: Apache-2.0

/// Why a process is in the report.
public enum ProcessRole: String, Sendable, Equatable {
    /// The person named it.
    case pointedAt
    /// It is below a process the person named.
    case descendant
    /// It is above a process the person named (only with `--ancestors`).
    case ancestor
}
