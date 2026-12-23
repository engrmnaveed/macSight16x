// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the SightVitals registry rule in Scripts/check-imports.swift (`RegistryCheck`), read as the
// one file that connects to a driver (Fans/SMCConnection.swift), to ask how fast the fans turn. The check fails unless
// it refuses exactly the lines marked `expect` below. This file is never built: no target or package includes Scripts/.
// Unmarked lines must pass: the six calls that find the driver, open it, call its method and close it.

import Darwin
import IOKit

func allowed(_ block: [UInt8]) {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("ExampleClass"))
    defer { IOObjectRelease(service) }
    var connection: io_connect_t = 0
    IOServiceOpen(service, mach_task_self_, 0, &connection)
    var answer = block
    var size = answer.count
    IOConnectCallStructMethod(connection, 2, block, block.count, &answer, &size)
    IOServiceClose(connection)
}

/// The driver may be called in that one way and in no other.
func called(_ connection: io_connect_t) {
    IOConnectCallMethod(connection, 2, nil, 0, nil, 0, nil, nil, nil, nil) // expect: refused
    IOConnectCallScalarMethod(connection, 0, nil, 0, nil, nil) // expect: refused
    IOConnectCallAsyncStructMethod(connection, 2, 0, nil, 0, nil, 0, nil, nil) // expect: refused
    IOConnectSetCFProperty(connection, "Example" as CFString, 1 as CFNumber) // expect: refused
    IOConnectSetNotificationPort(connection, 0, 0, 0) // expect: refused
    IOConnectMapMemory64(connection, 0, mach_task_self_, nil, nil, 0) // expect: refused
}

/// Nor may this file reach another driver, or read the registry.
func reached(_ service: io_service_t) {
    var all: io_iterator_t = 0
    IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("ExampleClass"), &all) // expect: refused
    _ = IORegistryEntryCreateCFProperty(service, "Example" as CFString, nil, 0) // expect: refused
    IORegistryEntrySetCFProperty(service, "Example" as CFString, 1 as CFNumber) // expect: refused
    _ = IOPMSleepSystem(service) // expect: refused
}

let client = IOHIDEventSystemClientCreate(kCFAllocatorDefault) // expect: refused
let hidden = dlsym(nil, "IOConnectCallStructMethod") // expect: refused

@_silgen_name("IOConnectCallStructMethod") // expect: refused
func declared(_ connection: UInt32, _ selector: UInt32) -> Int32

/* IOConnectCallMethod(connection, 2, nil, 0, nil, 0, nil, nil, nil, nil) */

let example = "IOConnectSetCFProperty"
