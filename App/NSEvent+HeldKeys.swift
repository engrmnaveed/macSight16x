// SPDX-License-Identifier: Apache-2.0

import AppKit

/// How the windows of Sight that take a key themselves read it, so that it works as it does in a menu
/// (docs/engineering/views.md §17.4).
extension NSEvent {
    /// The keys a person holds for a command. Not among them is what else an event is marked with: Caps Lock, the
    /// Globe key, and the mark that macOS gives every key of the keypad by itself.
    var heldKeys: ModifierFlags {
        modifierFlags.intersection([.command, .control, .option, .shift])
    }

    /// The character of a key pressed with Command and no other key, small, or `nil` for any other press.
    ///
    /// It is what the keyboard layout gives for the key with Command. The key by itself gives another in a layout that
    /// is not Latin, where no key would be Q, and in a few that are.
    var keyWithCommand: String? {
        heldKeys == .command ? characters?.lowercased() : nil
    }
}
