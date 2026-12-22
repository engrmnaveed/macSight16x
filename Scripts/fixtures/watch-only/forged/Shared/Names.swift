// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// One line for each name that Scripts/check-watch-only refuses in the folders Filter/ and Shared/ only, in the order of
// its lists, each held once in code and marked with the rule that must report it. A name added to a list is added here,
// or the check's self-test fails. The same names stand unmarked in ../Host and ../Tests, where they are allowed. This
// file is never built: no target or package includes Scripts/fixtures.

// Names that write a value's bytes, rebind memory or turn a reference into a raw address, so that a value could be
// made that the system never gave.
func forgeNames() {
    _ = withMemoryRebound // expect: forge
    _ = assumingMemoryBound // expect: forge
    _ = bindMemory // expect: forge
    _ = Unmanaged // expect: forge
    _ = toOpaque // expect: forge
    _ = fromOpaque // expect: forge
    _ = storeBytes // expect: forge
    _ = pointee // expect: forge
    _ = OpaquePointer // expect: forge
    _ = memcpy // expect: forge
    _ = memmove // expect: forge
    _ = memset // expect: forge
    _ = bcopy // expect: forge
    _ = bzero // expect: forge
    _ = initializeMemory // expect: forge
    _ = moveInitializeMemory // expect: forge
}

// Names that write into memory, allowed only in the three pinned files that need them (the check's EXCEPTIONS).
func writeNames() {
    _ = withUnsafeMutableBytes // expect: writes
    _ = copyMemory // expect: writes
}

// Names that read bytes through a raw pointer, allowed only in the same three pinned files.
func readNames() {
    _ = withUnsafeBytes // expect: reads
}

// Names that log, allowed only in the one pinned file that needs them.
func logNames() {
    _ = Logger // expect: logs
}

// Spellings that are not names.
func forgeSpellings() {
    _ = .init() // expect: forge
    _ = Made.self.init() // expect: forge
    _ = (Made.self).init() // expect: forge
    _ = type(of: made).init() // expect: forge
}

// State that no lock guards.
enum Held {
    nonisolated(unsafe) static let table = 1 // expect: statics
    static var count = 0 // expect: statics
    private static var hidden = 0 // expect: statics
    static private(set) var shown = 0 // expect: statics
    static @MainActor var isolated = 0 // expect: statics
}
