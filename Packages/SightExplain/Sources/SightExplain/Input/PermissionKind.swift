// SPDX-License-Identifier: Apache-2.0

/// A permission macOS gives an app, as the copy guide's table of permissions has them (§8, "Permissions").
///
/// The list is fixed, so a sentence names a permission in its own words ("your microphone", "Accessibility").
public enum PermissionKind: Sendable, Hashable, CaseIterable {
    /// The microphone.
    case microphone
    /// The camera.
    case camera
    /// Recording the screen.
    case screenRecording
    /// Full Disk Access: "all your files".
    case fullDiskAccess
    /// Accessibility: control of the Mac.
    case accessibility
    /// The Documents folder.
    case documentsFolder
}
