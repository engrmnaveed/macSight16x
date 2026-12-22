// SPDX-License-Identifier: Apache-2.0

/// What an entry's target compiles to, before the suffix list and the registry are read. The compiler makes a table's
/// entries from it, and `Policy.mostTableRecords` counts the most they can be, so the two never disagree on a target.
enum EntryForm {
    /// A domain, whose form depends on the suffix list.
    case domain(DomainName)
    /// One host, matched exactly.
    case host(DomainName)
    /// One entry that names no domain or host.
    case other(EntryName.Target)
    /// The agent's model provider's hosts.
    case modelProvider
    /// Nothing yet.
    case nothing

    init(_ target: ScopeEntry.Target) {
        switch target {
        case let .category(key): self = .other(.group(.category, TableString(kind: .categoryKey, text: key.rawValue)))
        case let .service(key): self = .other(.group(.service, TableString(kind: .serviceKey, text: key.rawValue)))
        case let .domain(name): self = .domain(name)
        case let .host(name): self = .host(name)
        case let .address(address): self = .other(.block(TableBlock(AddressRange(exactly: address))))
        case let .range(range): self = .other(.block(TableBlock(range)))
        case .anywhere: self = .other(.group(.anywhere, nil))
        case .ownModelProvider: self = .modelProvider
        case .connectedServices: self = .nothing
        }
    }
}
