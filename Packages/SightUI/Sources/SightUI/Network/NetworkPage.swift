// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the Network section shows, as the feed gives it. Until the pieces after the ledger's rows (the window's
/// wiring, the summary sentence and the states of F4), it is the ledger alone; they add their cases and what goes
/// with them.
public enum NetworkPage: Sendable, Hashable {
    /// The day's destinations, by service.
    case ledger(NetworkLedger)
}
