// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Deliberate mistakes for Scripts/check-notify-only: in the shared code (compiled into the client), making a system
// value from a number, hiding a type behind an alias, writing raw memory, reading a message outside its reader,
// opting out of concurrency checking, loading code, and imports the shared code may not make. Each refused line is
// marked `expect`; the unmarked lines are near misses that must pass. This file is never built: no target or package
// includes Scripts/fixtures.

import Darwin  // expect: import
import Foundation
import Network  // expect: import
// swiftlint:disable:next duplicate_imports
import func Darwin.open  // expect: import, io
// swiftlint:disable:next duplicate_imports
@_exported import Foundation  // expect: import
@testable import S6Client  // expect: import
#if !SWIFT_PACKAGE
    @testable import S6Shared  // expect: import
#endif
#if SWIFT_PACKAGE
#else
    @testable import S6Shared  // expect: import
#endif

typealias Kind = es_event_type_t  // expect: alias

func forged(_ kind: EventKind, _ message: UnsafePointer<es_message_t>, _ value: inout UInt32) {
    let made = es_event_type_t(7)  // expect: raw
    let built = es_event_type_t(rawValue: 7)  // expect: raw
    let maker = es_event_type_t.init  // expect: raw
    let other = type(of: kind).init("fork")  // expect: raw
    let named = EventKind(rawValue: "fork")  // expect: raw
    let bare: es_event_type_t = .init(7)  // expect: forge
    let cast = unsafeBitCast(value, to: es_event_type_t.self)  // expect: forge
    withUnsafeMutableBytes(of: &value) { $0.storeBytes(of: 7, as: UInt32.self) }  // expect: forge
    let version = message.pointee.version  // expect: pointer
    let client: OpaquePointer? = nil  // expect: pointer
    let symbol = dlsym(handle, "e" + "s_respond_auth_result")  // expect: loading
    // Near misses: a declaration of a raw value, a type's own initializer, and a read-only buffer.
    let length = [UInt8](repeating: 0, count: 4).withUnsafeBytes { $0.count }
    let pair = Pair.init(first: 1, second: 2)
}

extension es_event_type_t: @retroactive ExpressibleByIntegerLiteral {}  // expect: raw

final class Box: @unchecked Sendable {}  // expect: sendable
nonisolated(unsafe) var shared = 0  // expect: sendable
@preconcurrency import Dispatch  // expect: sendable, import
let launch = "NSEndpointSecurityEarlyBoot"  // expect: earlyboot
