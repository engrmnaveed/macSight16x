// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the SightVitals registry rule in Scripts/check-imports.swift (`RegistryCheck`), read as the
// one file that uses the HID event system (Temperature/HIDEventSystem.swift). The check fails unless it refuses exactly
// the lines marked `expect` below. This file is never built: no target or package includes Scripts/. Unmarked lines
// must pass: the library, the look-up, and the names of the six functions that read a temperature.

import Darwin
import Foundation

let library = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
let allowed = [
    dlsym(library, "IOHIDEventSystemClientCreate"),
    dlsym(library, "IOHIDEventSystemClientSetMatching"),
    dlsym(library, "IOHIDEventSystemClientCopyServices"),
    dlsym(library, "IOHIDServiceClientCopyProperty"),
    dlsym(library, "IOHIDServiceClientCopyEvent"),
    dlsym(library, "IOHIDEventGetFloatValue"),
]

// To be told of events is how a program would follow the keyboard and the pointer.
let told = dlsym(library, "IOHIDEventSystemClientRegisterEventCallback") // expect: refused
let scheduled = dlsym(library, "IOHIDEventSystemClientScheduleWithRunLoop") // expect: refused
let activated = dlsym(library, "IOHIDEventSystemClientActivate") // expect: refused
let manager = dlsym(library, "IOHIDManagerCreate") // expect: refused

// Nor may it write to a service, or read more of an event than one number.
let written = dlsym(library, "IOHIDServiceClientSetProperty") // expect: refused
let whole = dlsym(library, "IOHIDEventCreateData") // expect: refused
let called = IOHIDEventSystemClientCopyProperty(library, "Example" as CFString) // expect: refused

// Nor reach the registry or a driver from here.
let entry = dlsym(library, "IORegistryEntryCreateCFProperties") // expect: refused
let driver = dlsym(library, "IOServiceOpen") // expect: refused
let matching = IOServiceMatching("ExampleClass") // expect: refused

@_silgen_name("IOHIDEventGetFloatValue") // expect: refused
func hidden(_ event: UInt32, _ field: Int32) -> Double

/* dlsym(library, "IOHIDManagerCreate") */

let example = "PMU tdie1"
