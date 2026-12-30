// SPDX-License-Identifier: Apache-2.0

import AppKit
import Testing

/// A key as macOS tells a window of it, for the tests that press one. The event is made here and given to a window of
/// the tests' own; none is ever posted.
///
/// A keyboard layout may give one character for a key by itself and another with Command. A test says both, so it does
/// not go by the layout of the Mac it runs on.
struct PressedKey: Sendable, CustomTestStringConvertible {
    /// What the key gives with the keys that are held.
    let text: String
    /// What it gives with nothing held.
    let bare: String
    let code: UInt16

    init(_ text: String, bare: String? = nil, code: UInt16) {
        self.text = text
        self.bare = bare ?? text
        self.code = code
    }

    var testDescription: String {
        "\(text), bare \(bare), key \(code)"
    }

    /// A press of it with these keys held, or what AppKit sends while it stays down after a press.
    @MainActor
    func event(
        held: NSEvent.ModifierFlags = [], at time: TimeInterval = 0, staysDown: Bool = false,
        in window: NSWindow? = nil
    ) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: held, timestamp: time,
            windowNumber: window?.windowNumber ?? 0, context: nil,
            characters: text, charactersIgnoringModifiers: bare, isARepeat: staysDown, keyCode: code
        ))
    }
}

extension PressedKey {
    static let escape = PressedKey("\u{1B}", code: 53)
    static let returnKey = PressedKey("\r", code: 36)
    static let tab = PressedKey("\t", code: 48)
    static let comma = PressedKey(",", code: 43)
    static let letterQ = PressedKey("q", code: 12)
    static let letterW = PressedKey("w", code: 13)
    static let space = PressedKey(" ", code: 49)
    // The characters AppKit has for the keys that give none (`NSEvent.SpecialKey`).
    static let upArrow = PressedKey("\u{F700}", code: 126)
    static let downArrow = PressedKey("\u{F701}", code: 125)
    static let leftArrow = PressedKey("\u{F702}", code: 123)
    static let rightArrow = PressedKey("\u{F703}", code: 124)
    /// Tab with Shift, which comes with a character of its own.
    static let backTab = PressedKey("\u{19}", code: 48)
    static let home = PressedKey("\u{F729}", code: 115)
    static let end = PressedKey("\u{F72B}", code: 119)
    static let pageUp = PressedKey("\u{F72C}", code: 116)
    static let pageDown = PressedKey("\u{F72D}", code: 121)

    /// Command alone, and with what a person does not hold for it or macOS adds by itself: Caps Lock, the mark of a
    /// key of the keypad, and the Globe key.
    static let command: [NSEvent.ModifierFlags] = [
        .command, [.command, .capsLock], [.command, .numericPad], [.command, .function],
    ]

    /// What is not Command alone, with Caps Lock on too.
    static let notCommandAlone: [NSEvent.ModifierFlags] = [
        [], .capsLock, .shift, .control, [.command, .option], [.command, .shift], [.command, .control],
        [.command, .shift, .capsLock],
    ]
}
