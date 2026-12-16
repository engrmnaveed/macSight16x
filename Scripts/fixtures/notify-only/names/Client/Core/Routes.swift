// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Ways round the previous check that a review found, as a careless or a cunning edit would write them, each refused by
// the rule that holds it now, and the near misses beside them that must pass. This file is never built: no target or
// package includes Scripts/fixtures.

import Darwin
import EndpointSecurity

// Declared cases of an enum are not calls, wherever they stand in its case list.
enum Descriptor {
    case fork(Int32), read
    static let current: Int32 = 3
}

// swiftlint:disable:next line_length
func routes(_ message: UnsafePointer<es_message_t>, _ buffer: inout [UInt8]) {  // expect: kind=es_message_t, pointer=UnsafePointer
    // A message read outside the reader through a subscript, and written through a pointer made mutable.
    _ = message[0].version  // expect: message=message[
    _ = UnsafeMutablePointer(mutating: message)  // expect: pointer=UnsafeMutablePointer
    // A function's name in parentheses, then called; a call under a comment that ends in the word func.
    _ = (read)(0, &buffer, 16)  // expect: io=read
    // nothing here is a func
    _ = read(0, &buffer, 16)  // expect: io=read(
    // the same, as a statement of its own after a comment that ends in func
    read(0, &buffer, 16)  // expect: io=read(
    // A switch's case that calls a function is not a declared case.
    switch Int32(0) {
    case close(Descriptor.current), -1: break  // expect: io=close(, shadow=close
    default: break
    }
    // The system's function through a module that re-exports it.
    _ = EndpointSecurity.read(0, &buffer, 16)  // expect: io=EndpointSecurity.read
    // A name bound by a pattern is ours, not the system's.
    if case let .some(count) = Optional(1) { _ = count }
}
