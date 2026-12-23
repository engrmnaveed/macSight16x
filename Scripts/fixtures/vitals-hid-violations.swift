// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the SightVitals registry rule in Scripts/check-imports.swift (`RegistryCheck`), read as the
// one file that uses the HID event system (Temperature/HIDEventSystem.swift). The check fails unless it refuses exactly
// the lines marked `expect` below. This file is never built: no target or package includes Scripts/. Unmarked lines
// must pass: the library, the look-up, the eight functions that read a temperature, and the types they work on.

import Darwin
import Foundation
import IOKit.hidsystem

let library = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
let lookedUp = [
    dlsym(library, "IOHIDEventSystemClientCreate"),
    dlsym(library, "IOHIDEventSystemClientSetMatching"),
    dlsym(library, "IOHIDServiceClientCopyEvent"),
    dlsym(library, "IOHIDEventGetFloatValue"),
]

func allowed(_ client: IOHIDEventSystemClient, _ service: IOHIDServiceClient) {
    _ = IOHIDEventSystemClientCopyServices(client)
    _ = IOHIDServiceClientConformsTo(service, 1, 2)
    _ = IOHIDServiceClientCopyProperty(service, "Example" as CFString)
    _ = IOHIDServiceClientGetRegistryID(service)
}

// To be told of events is how a program would follow the keyboard and the pointer.
let told = dlsym(library, "IOHIDEventSystemClientRegisterEventCallback") // expect: refused
let scheduled = dlsym(library, "IOHIDEventSystemClientScheduleWithRunLoop") // expect: refused
let activated = dlsym(library, "IOHIDEventSystemClientActivate") // expect: refused
let manager = dlsym(library, "IOHIDManagerCreate") // expect: refused
let asked = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) // expect: refused

// Nor may it write to a service or to the system, or read more of an event than one number.
let written = dlsym(library, "IOHIDServiceClientSetProperty") // expect: refused
let whole = dlsym(library, "IOHIDEventCreateData") // expect: refused
let called = IOHIDEventSystemClientCopyProperty(library, "Example" as CFString) // expect: refused
let set = IOHIDServiceClientSetProperty(library, "Example" as CFString, 1 as CFNumber) // expect: refused

// Nor reach the registry or a driver from here.
let entry = dlsym(library, "IORegistryEntryCreateCFProperties") // expect: refused
let driver = dlsym(library, "IOServiceOpen") // expect: refused
let matching = IOServiceMatching("ExampleClass") // expect: refused

@_silgen_name("IOHIDEventGetFloatValue") // expect: refused
func hidden(_ event: UInt32, _ field: Int32) -> Double

/* dlsym(library, "IOHIDManagerCreate") */

let example = "PMU tdie1"
