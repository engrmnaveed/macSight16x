// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Finds the app bundle a program lives in, from its path alone.
///
/// The bundle is the outermost path component whose name ends in `.app`, in any letter case, with a name
/// before it and something inside it. The path must be absolute and have no `.` or `..` components. What
/// this finds is a location, never an identity: see `AttributedActor.app(bundlePath:)`.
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
            if isDotOrDotDot(component) {
                return nil
            }
            if bundleEnd == nil {
                if isAppName(component) {
                    bundleEnd = end
                }
            } else if !component.isEmpty {
                holdsSomething = true
            }
            guard end != utf8.endIndex else { break }
            start = utf8.index(after: end)
        }
        guard let bundleEnd, holdsSomething else { return nil }
        return ObservedString(String(text[..<bundleEnd]))
    }

    private static let slash = UInt8(ascii: "/")
    private static let dot = UInt8(ascii: ".")

    /// Whether a component is `.` or `..`, which would make the location ambiguous.
    private static func isDotOrDotDot(_ component: Substring.UTF8View) -> Bool {
        component.count <= 2 && !component.isEmpty && component.allSatisfy { $0 == dot }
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
