// SPDX-License-Identifier: Apache-2.0

public extension ProcessStreamAudit {
    /// How many parent links the audit follows above a process when it checks that ancestors come first.
    ///
    /// The contract has no such limit; the audit has one so that its cost per event stays fixed on a long chain of
    /// processes. It is far beyond the 32 links the lineage resolver reads (actors-and-agents §2). In a chain deeper
    /// than this, the audit can miss an ancestor reported after its descendant.
    static let ancestorLimit = 1024
}
