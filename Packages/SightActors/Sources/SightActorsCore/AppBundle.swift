// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Finds the app bundle a program lives in, from its path alone.
///
/// The bundle is the outermost path component whose name ends in `.app`, in any letter case, with a name
/// before it and something inside it. The path must be absolute and have no empty, `.` or `..` components.
/// What this finds is a location, never an identity: see `AttributedActor.app(bundlePath:)`.
enum AppBundle {
    /// The path of the outermost app bundle that holds the program, or `nil` if there is none.
    static func enclosing(_ path: Observed<ObservedString>) -> ObservedString? {
        guard case let .known(path) = path else { return nil }
        let text = path.untrusted
        let utf8 = text.utf8
        guard utf8.first == slash else { return nil }

        var bundleEnd: String.Index?
        var holdsSomething = false
        var start = utf8.index(after: utf8.startIndex)
        while true {
            let end = utf8[start...].firstIndex(of: slash) ?? utf8.endIndex
            let component = utf8[start ..< end]
            if isEmptyOrDots(component) {
                return nil
            }
            if bundleEnd == nil {
                if isAppName(component) {
                    bundleEnd = end
                }
            } else {
                holdsSomething = true
            }
            guard end != utf8.endIndex else { break }
            start = utf8.index(after: end)
        }
        guard let bundleEnd, holdsSomething else { return nil }
        return ObservedString(String(text[..<bundleEnd]))
    }

    /// The name of a bundle: its folder's name without the `.app` extension, as observed. A path whose last
    /// component does not end in `.app` after a name keeps that whole component. Untrusted, and never an
    /// identity.
    static func name(of bundle: ObservedString) -> ObservedString {
        let text = bundle.untrusted
        let utf8 = text.utf8
        let start = utf8.lastIndex(of: slash).map { utf8.index(after: $0) } ?? utf8.startIndex
        let component = utf8[start...]
        // The extension is four ASCII bytes, so cutting before it never splits a character's encoding.
        let end = isAppName(component) ? utf8.index(utf8.endIndex, offsetBy: -4) : utf8.endIndex
        return ObservedString(String(text[start ..< end]))
    }

    private static let slash = UInt8(ascii: "/")
    private static let dot = UInt8(ascii: ".")

    /// Whether a component is empty, `.` or `..`, any of which makes the location ambiguous.
    private static func isEmptyOrDots(_ component: Substring.UTF8View) -> Bool {
        component.count <= 2 && component.allSatisfy { $0 == dot }
    }

    /// Whether a component ends in `.app`, in any letter case, after at least one other byte.
    private static func isAppName(_ component: Substring.UTF8View) -> Bool {
        guard component.count > 4 else { return false }
        let suffix = component.suffix(4)
        var bytes = suffix.makeIterator()
        return bytes.next() == dot
            && bytes.next().map(lowercased) == UInt8(ascii: "a")
            && bytes.next().map(lowercased) == UInt8(ascii: "p")
            && bytes.next().map(lowercased) == UInt8(ascii: "p")
    }

    /// Lowercases an ASCII letter and leaves every other byte as it is.
    private static func lowercased(_ byte: UInt8) -> UInt8 {
        (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains(byte) ? byte | 0x20 : byte
    }
}
