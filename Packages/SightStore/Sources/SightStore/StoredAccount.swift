// SPDX-License-Identifier: Apache-2.0

import SightFlows

// Whose account a process belongs to, between the process and its row. All of the store goes through these two, so that
// a change of what an account may be, or of how it is told, is a change here and in `StoreSQL` alone.

extension FlowProcess {
    /// The account, as the process's row is to hold it.
    var storedAccount: FlowFact<FlowAccount> {
        account
    }
}

extension FlowRow {
    /// The account a process's row holds.
    func storedAccount() throws -> FlowFact<FlowAccount> {
        try codedFact("account", reason: "account_unknown")
    }
}
