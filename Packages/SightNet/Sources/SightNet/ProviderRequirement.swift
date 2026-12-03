// SPDX-License-Identifier: Apache-2.0

/// Something the person has to approve in System Settings before a provider can run.
public enum ProviderRequirement: String, Sendable, Codable, Hashable, CaseIterable {
    /// Approve the system extension.
    case approveSystemExtension
    /// Allow the network filter.
    case allowNetworkFilter
}
