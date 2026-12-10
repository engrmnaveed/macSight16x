// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What kind of service a knowledge base entry is: one of a fixed list, in the copy guide's order (copy guide §5,
/// destinations.md §6.3). The words shown for each belong to the copy guide, never to this type.
///
/// Three things a person sees in the same place are not here, because no file may state them: the person's own
/// services (their own label, kept on this Mac), an unrecognized host (no entry matches it) and this Mac only (decided
/// from the address alone). The raw values are the keys a scope names a category by (`CategoryKey` in the policy).
public enum DestinationCategory: String, Sendable, Hashable, CaseIterable, PubliclyLoggable {
    /// Services that run AI models, such as an API that answers prompts.
    case modelProviders = "model-providers"
    /// Hosts of source code, such as a Git host.
    case codeHosting = "code-hosting"
    /// Registries packages are installed from.
    case packageRegistries = "package-registries"
    /// Documentation sites.
    case documentation
    /// Messaging and mail.
    case messaging
    /// Analytics and telemetry.
    case analytics
    /// Content delivery: pictures, video and page files.
    case contentDelivery = "content-delivery"
}
