// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What a list of processes or apps is ordered by.
public enum ProcessMeasure: String, Sendable, Codable, Hashable, CaseIterable {
    /// CPU time per second, in cores.
    case cpu
    /// Physical memory footprint, in bytes.
    case memory
    /// Bytes read and written per second, together.
    case disk
    /// The CPU's energy per second, in watts.
    case energy

    /// The figure for this measure, from a record's figures. Disk is unknown when either of its parts is.
    func value(
        cpu: Observed<Double>,
        memory: Observed<Double>,
        diskRead: Observed<Double>,
        diskWrite: Observed<Double>,
        energy: Observed<Double>
    ) -> Observed<Double> {
        switch self {
        case .cpu: cpu
        case .memory: memory
        case .energy: energy
        case .disk:
            switch (diskRead, diskWrite) {
            case let (.known(read), .known(write)): .known(read + write)
            case let (.unknown(reason), _), let (_, .unknown(reason)): .unknown(reason)
            }
        }
    }
}
