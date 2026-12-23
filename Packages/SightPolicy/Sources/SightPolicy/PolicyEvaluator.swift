// SPDX-License-Identifier: Apache-2.0

/// Reads a decision table to say what was noticed about a flow and what becomes of it (policy-engine §2, §4, §8.6).
///
/// It is made once for each table the filter takes, off the flow path, and is then a constant: every answer depends on
/// its arguments alone. It reads no clock, file or global, keeps nothing between calls, and its work is bounded by the
/// table's own limits.
public struct PolicyEvaluator: Sendable {
    /// The table, which is read in this way only.
    let table: TableReader

    /// What the table is looked up by.
    let index: TableIndex

    /// Makes an evaluator for one table.
    public init(_ table: DecisionTable) {
        self.init(table, probe: nil)
    }

    /// Makes an evaluator that tells `probe` of each read a decision makes (`TableReader`). Those the index takes to
    /// make are not among them.
    init(_ table: DecisionTable, probe: TableReader.Probe?) {
        self.table = TableReader(table, probe: probe)
        index = TableIndex(TableReader(table))
    }
}
