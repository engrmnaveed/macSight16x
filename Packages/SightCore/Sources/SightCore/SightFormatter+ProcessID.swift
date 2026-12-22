// SPDX-License-Identifier: Apache-2.0

public extension SightFormatter {
    /// A process's identifier as people write it: its digits alone, never grouped as a count ("48213"), whatever the
    /// locale, as a port is (`port(_:)`). A value the system gives no process, below zero or past 32 bits, gives the
    /// placeholder.
    func processID(_ value: Int) -> String {
        guard (0 ... Int(Int32.max)).contains(value) else { return Self.placeholder }
        return String(value)
    }
}
