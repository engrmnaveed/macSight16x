// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightNet

/// Why demo mode could not make the sample day's activity (`DemoActivity`) or its agents (`DemoAgents`). Each case
/// means the sample tables are broken, never anything about the Mac, and a test holds the tables to none of them.
public enum DemoActivityRefusal: Error, Sendable, Hashable {
    /// The reader refused the demo's knowledge base file.
    case knowledgeBase(DestinationRefusal)
    /// An input made from the sample tables contradicts itself.
    case input(InputRefusal)
    /// The evidence of the sample day's possible agent contradicts itself.
    case agents(AgentsInputRefusal)
    /// A sample connection lacks a fact its input is made from: its process, the actor behind it, its far end or
    /// what the tables state about it.
    case incompleteRecord
}
