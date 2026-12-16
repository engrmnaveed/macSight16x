// SPDX-License-Identifier: Apache-2.0

public extension AgentRegistry {
    /// What this registry's strings cost the decision table's string pool: the key of each agent and bot, and each
    /// model host of any entry once, as its bytes and two more (`RegistryLimits.poolBytesPerString`). These are the
    /// strings the policy compiler can take from a registry. A file that costs more than
    /// `RegistryLimits.tablePoolBytes` is refused as it is read, so this is never above it.
    ///
    /// Worked out from the entries alone, by a rule written apart from the reader's running count, so that a test can
    /// hold the two to each other. The policy package holds it to what compiling the registry adds to the pool.
    var tablePoolBytes: Int {
        let perString = RegistryLimits.poolBytesPerString
        var total = 0
        for entry in entries where entry.kind != .app {
            total += entry.key.rawValue.utf8.count + perString
        }
        // Byte for byte, as the pool compares strings.
        var hosts: Set<[UInt8]> = []
        for host in entries.flatMap(\.modelHosts) where hosts.insert(Array(host.untrusted.utf8)).inserted {
            total += host.untrusted.utf8.count + perString
        }
        return total
    }
}
