// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Deliberate mistakes for Scripts/check-notify-only: in the shared code (compiled into the client), making a system
// value from a number, hiding a type behind an alias, writing raw memory, reading a message outside its reader,
// opting out of concurrency checking, loading code, and imports the shared code may not make. Each refused line is
// marked `expect`; the unmarked lines are near misses that must pass. This file is never built: no target or package
// includes Scripts/fixtures.

import Darwin  // expect: import=import Darwin
import Foundation
import Network  // expect: import=import Network
// swiftlint:disable:next duplicate_imports
import func Darwin.open  // expect: import=import func Darwin.open, io=Darwin.open, shadow=Darwin
// swiftlint:disable:next duplicate_imports
@_exported import Foundation  // expect: import=@_exported import Foundation, loading=_exported
@testable import S6Client  // expect: import=@testable import S6Client
#if !SWIFT_PACKAGE
    @testable import S6Shared  // expect: import=@testable import S6Shared
#endif
#if SWIFT_PACKAGE
#else
    @testable import S6Shared  // expect: import=@testable import S6Shared
#endif

typealias Kind = es_event_type_t  // expect: alias=typealias, kind=es_event_type_t

// swiftlint:disable:next line_length
func forged(_ kind: EventKind, _ message: UnsafePointer<es_message_t>, _ value: inout UInt32) {  // expect: kind=es_message_t, pointer=UnsafePointer
    let made = es_event_type_t(7)  // expect: raw=es_event_type_t(, kind=es_event_type_t
    let built = es_event_type_t(rawValue: 7)  // expect: raw=es_event_type_t(, kind=es_event_type_t
    let maker = es_event_type_t.init  // expect: raw=es_event_type_t.init, forge=.init, kind=es_event_type_t
    let other = type(of: kind).init("fork")  // expect: raw=type(of:
    let named = EventKind(rawValue: "fork")  // expect: raw=rawValue:
    let bare: es_event_type_t = .init(7)  // expect: forge=.init(, kind=es_event_type_t
    // swiftlint:disable:next no_space_in_method_call
    let commented = es_event_type_t/**/(7)  // expect: raw=es_event_type_t/**/(, kind=es_event_type_t
    let wrapped = (es_event_type_t)(7)  // expect: raw=es_event_type_t)(, kind=es_event_type_t
    let meta = es_event_type_t.self  // expect: raw=es_event_type_t.self, kind=es_event_type_t
    // swiftlint:disable:next line_length
    let cast = unsafeBitCast(value, to: es_event_type_t.self)  // expect: forge=unsafeBitCast, kind=es_event_type_t, raw=es_event_type_t.self
    // swiftlint:disable:next line_length
    withUnsafeMutableBytes(of: &value) { $0.storeBytes(of: 7, as: UInt32.self) }  // expect: forge=withUnsafeMutableBytes
    let version = message.pointee.version  // expect: pointer=pointee
    let client: OpaquePointer? = nil  // expect: pointer=OpaquePointer
    let symbol = dlsym(handle, "e" + "s_respond_auth_result")  // expect: loading=dlsym
    // Near misses: a declaration of a raw value, a type's own initializer, and a read-only buffer.
    let length = [UInt8](repeating: 0, count: 4).withUnsafeBytes { $0.count }
    let pair = Pair.init(first: 1, second: 2)
}

// swiftlint:disable:next line_length
extension es_event_type_t: @retroactive ExpressibleByIntegerLiteral {}  // expect: raw=extension es_, kind=es_event_type_t, shadow=extension es_event_type_t

final class Box: @unchecked Sendable {}  // expect: sendable=@unchecked
nonisolated(unsafe) var shared = 0  // expect: sendable=nonisolated(unsafe)
@preconcurrency import Dispatch  // expect: sendable=@preconcurrency, import=@preconcurrency import Dispatch
let launch = "NSEndpointSecurityEarlyBoot"  // expect: earlyboot=NSEndpointSecurityEarlyBoot
