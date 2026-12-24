// SPDX-License-Identifier: Apache-2.0

/// What can go wrong with an update, as far as a person can be told. `UpdateText.fault(_:release:running:)` has the
/// line for each.
public enum UpdateFault: Sendable, Hashable, CaseIterable {
    /// The list of versions could not be fetched or read, or the check ended with no answer.
    case noAnswer
    /// The list of versions was not signed with the key this app holds, or was changed after it was signed.
    case listNotSigned
    /// The new version could not be fetched.
    case downloadFailed
    /// The new version was not signed with the key this app holds, or was changed after it was signed. A download that
    /// was damaged on its way looks the same.
    case downloadNotSigned
    /// The new version was fetched, and could not be put in the place of this one.
    case installFailed
    /// This account may not replace the app. It is found out before anything is fetched.
    case accountMayNotReplace
}
