// SPDX-License-Identifier: Apache-2.0

public extension DestinationKnowledgeBase {
    /// What this knowledge base's strings cost the decision table's string pool: each service's key, each category once
    /// and each domain and shared domain, as its bytes and two more (`DestinationLimits.poolBytesPerString`). A file
    /// that costs more than `DestinationLimits.tablePoolBytes` is refused as it is read, so this is never above it.
    ///
    /// Worked out from the services alone, by a rule written apart from the reader's running count, so that a test can
    /// hold the two to each other. The policy package holds it to what its adapter really adds to the pool, as an
    /// upper bound of it: the pool keeps a string once, so a name the policy also holds costs the pool nothing more.
    var tablePoolBytes: Int {
        let perString = DestinationLimits.poolBytesPerString
        var total = 0
        for service in services {
            total += service.key.rawValue.utf8.count + perString
            for domain in service.domains + service.sharedDomains {
                total += domain.untrustedBytes.count + perString
            }
        }
        for category in Set(services.map(\.category)) {
            total += category.rawValue.utf8.count + perString
        }
        return total
    }
}
