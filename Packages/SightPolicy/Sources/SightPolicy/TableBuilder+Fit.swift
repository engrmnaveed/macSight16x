// SPDX-License-Identifier: Apache-2.0

extension TableBuilder {
    /// The table these records make, with as many of the sessions and as much of the history as there is room for
    /// (`ObservedFit`). `header` is given what was kept, since the header says what was left out.
    ///
    /// Refuses records that do not fit without any session or history, and a table the decoder would refuse.
    func table(header: (ObservedFit.Kept) -> TableHeader) throws(CompileRefusal) -> DecisionTable {
        var fitted = self
        fitted.sessions = []
        fitted.known = []
        fitted.usualUpload = [:]
        let base = fitted.measure()
        try Self.requireFits(base.count, bytes: base.encodedByteCount)
        let kept = ObservedFit.fit(base: base, sessions: sessions, known: known, usualUpload: usualUpload)
        fitted.sessions = kept.sessions
        fitted.known = kept.known
        fitted.usualUpload = kept.usualUpload
        let table = fitted.build(header: header(kept))
        // Sessions and history were fitted to the room the measure left, so the table fits; checked again as a
        // backstop.
        try Self.requireFits(table.count, bytes: table.encodedByteCount)
        try PolicyCompiler.requireConsistent(table)
        return table
    }

    /// Refuses a table past a section's cap or past 4 MiB.
    private static func requireFits(_ count: (TableSection) -> Int, bytes: Int) throws(CompileRefusal) {
        for section in TableSection.allCases where count(section) > section.maximumCount {
            throw .tooManyRecords(section)
        }
        guard bytes <= TableLimits.totalBytes else { throw .tooLarge }
    }
}
