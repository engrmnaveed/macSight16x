// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the SightVitals registry rule in Scripts/check-imports.swift (`RegistryCheck`), read as the
// one file that reads undocumented keys (DeviceRegistry.swift). The check fails unless it refuses exactly the lines
// marked `expect` below. This file is never built: no target or package includes Scripts/. Unmarked lines must pass:
// the four calls that find an entry, read one key of it and release it.

import Foundation
import IOKit

func read(_ key: String) -> Any? {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("ExampleClass"))
    defer { IOObjectRelease(service) }
    return IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
}

func copyWhole(_ service: io_service_t) {
    var properties: Unmanaged<CFMutableDictionary>?
    IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) // expect: refused
    var buffer = [CChar](repeating: 0, count: 128)
    var size = UInt32(buffer.count)
    IORegistryEntryGetProperty(service, "Example", &buffer, &size) // expect: refused
}

func search(_ service: io_service_t) {
    _ = IORegistryEntrySearchCFProperty(service, kIOServicePlane, "Example" as CFString, nil, 0) // expect: refused
    var children: io_iterator_t = 0
    IORegistryEntryGetChildIterator(service, kIOServicePlane, &children) // expect: refused
    var all: io_iterator_t = 0
    IORegistryCreateIterator(kIOMainPortDefault, kIOServicePlane, 0, &all) // expect: refused
}

func write(_ service: io_service_t) {
    IORegistryEntrySetCFProperty(service, "Example" as CFString, 1 as CFNumber) // expect: refused
    IORegistryEntrySetCFProperties(service, ["Example": 1] as CFDictionary) // expect: refused
}

func connect(_ service: io_service_t) {
    var connection: io_connect_t = 0
    IOServiceOpen(service, mach_task_self_, 0, &connection) // expect: refused
    IOConnectCallStructMethod(connection, 2, nil, 0, nil, nil) // expect: refused
    IOConnectSetCFProperty(connection, "Example" as CFString, 1 as CFNumber) // expect: refused
    IOServiceClose(connection) // expect: refused
    IOServiceRequestProbe(service, 0) // expect: refused
}

let hidden = dlsym(nil, "IORegistryEntrySetCFProperties") // expect: refused

/* IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) */

let example = "IORegistryEntrySetCFProperty"
