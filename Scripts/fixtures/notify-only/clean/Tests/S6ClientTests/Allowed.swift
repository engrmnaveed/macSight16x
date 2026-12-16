// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// What the tests may do and the client may not, for Scripts/check-notify-only: build messages in memory, name the
// SDK's constants (authorization ones too, to show they are not read), wait, print and name their own Process.
// Nothing in this file is marked, and the check must find nothing in it. This file is never built: no target or
// package includes Scripts/fixtures.

import Darwin
import EndpointSecurity
import Foundation
import Security
@testable import S6Client
@testable import S6Shared
import Testing

typealias Arena = UnsafeMutablePointer<es_message_t>

struct MessageArena {
    struct Process {
        var number: Int32 = 1
    }

    func message(_ arena: Arena, process: Process = Process()) -> Arena {
        arena.pointee.version = 4
        arena.pointee.event_type = ES_EVENT_TYPE_AUTH_EXEC
        arena.pointee.action_type = es_action_type_t(rawValue: 0)
        let raw = UnsafeMutableRawPointer(arena)
        raw.withMemoryRebound(to: UInt8.self, capacity: 1) { $0.pointee = UInt8(process.number) }
        return arena
    }
}

@Test func everyEventTypeIsSwept() {
    let last = ES_EVENT_TYPE_LAST.rawValue
    let granted = ES_TCC_AUTHORIZATION_RIGHT_ALLOWED
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
    _ = withUnsafeMutablePointer(to: &info) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    print(last, granted, count)
    Thread.sleep(forTimeInterval: 0.01)
    let deadline = DispatchTime.now()
    _ = deadline
}
