// SPDX-License-Identifier: Apache-2.0

/// That nobody signed a program, on the rows that say who did (store.md §15.2 and §15.4).
extension StoreSQL {
    /// Migration `flows-3`: a program that was read and names nobody is told from one that was not read. In a browser's
    /// folder where it connects is stored of neither. Under a browser's name from elsewhere it is of the first alone,
    /// and so it is of a file called like a listed browser's program.
    ///
    /// The tables ask for a reason wherever there is no identifier, and that stays 2: the provider gave none. The flag
    /// beside it says why, that there is none, and stands with no other reason. A row from before says nothing of it,
    /// and reads as it did. `ALTER TABLE` adds no rule of the table's own, so this one stands on the flag's column.
    static let flows3 = """
    ALTER TABLE process ADD COLUMN signing_none INTEGER NOT NULL DEFAULT 0
      CONSTRAINT signing_none_flag CHECK (signing_none IN (0, 1))
      CONSTRAINT signing_none_without_id CHECK (signing_none = 0 OR (signing_id IS NULL AND signing_unknown IS 2));
    ALTER TABLE session ADD COLUMN root_signing_none INTEGER NOT NULL DEFAULT 0
      CONSTRAINT root_signing_none_flag CHECK (root_signing_none IN (0, 1))
      CONSTRAINT root_signing_none_without_id
        CHECK (root_signing_none = 0 OR (root_signing_id IS NULL AND root_signing_unknown IS 2));
    """
}
