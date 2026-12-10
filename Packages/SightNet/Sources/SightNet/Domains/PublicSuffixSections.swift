// SPDX-License-Identifier: Apache-2.0

/// Which of the public suffix list's two sections a lookup uses.
public enum PublicSuffixSections: Sendable, Hashable, CaseIterable {
    /// The ICANN section only: endings delegated in the root zone and by the registries under it, such as `co.uk`.
    case icann
    /// Both sections: also the private section, endings under which a company's customers each get a name, such as
    /// `github.io`.
    case icannAndPrivate
}
