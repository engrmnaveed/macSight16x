// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// For Scripts/check-notify-only: the message reader may name pointee, and nothing else here may name the system's
// pointer to a client. This file is never built: no target or package includes Scripts/fixtures.

import EndpointSecurity

func version(of message: UnsafePointer<es_message_t>) -> UInt32 {
    let handle: OpaquePointer? = nil  // expect: pointer=OpaquePointer
    return message.pointee.version
}

// The reader may name the system's event type; it may not make one from a number, in any of these spellings.
// es_event_type_t(7)  // expect: raw=es_event_type_t(
// Array<es_event_type_t>.Element(0)  // expect: raw=es_event_type_t>.Element
// (es_event_type_t).init(0)  // expect: raw=es_event_type_t).init
// extension es_event_type_t  // expect: raw=extension es_
// type(of: kind)  // expect: raw=type(of:
