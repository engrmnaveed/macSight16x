// SPDX-License-Identifier: Apache-2.0

/// Whether there is anybody to ask about a hold: whether the app is connected, and whether its prompt can be seen
/// (policy-engine §6).
///
/// The app says it, from what macOS tells it of the displays, of the person's session and of the prompt's own window
/// (`docs/engineering/architecture.md` §9). It cannot tell whether anybody looks, nor see a window that covers only a
/// part of the prompt, so `inSight` means that nothing is known to hide it, and no more.
public enum PromptSight: String, Sendable, Codable, Hashable, CaseIterable {
    /// No app is connected. A hold ends as it opens, with nobody asked.
    case noApp
    /// The app is connected and its prompt cannot be seen. Holds wait, since the person may be back before their cap,
    /// but no countdown runs, and one that ends like that is one nobody was asked about.
    case outOfSight
    /// The app is connected and its prompt can be seen.
    case inSight
}
