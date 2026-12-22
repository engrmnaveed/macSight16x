// SPDX-License-Identifier: Apache-2.0

/// Why a destination counts as not recognized (policy-engine §4). Both count alike in the score and differ in what may
/// be said: the knowledge base may still name a service for the destination, on every screen that shows it.
public enum Unrecognized: String, Sendable, Codable, Hashable, CaseIterable {
    /// The knowledge base names no service for it.
    case noService
    /// The knowledge base names a service for it, and that does not say whose it is: a domain many customers share, a
    /// service for only some of its names, or any service while the public suffix list is not known.
    case ownerNotCertain
}
