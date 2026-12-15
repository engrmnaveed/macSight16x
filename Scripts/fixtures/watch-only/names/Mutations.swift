// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// One line for each of the ten changes to the first version of Scripts/check-watch-only that no test noticed. Each is
// the name, or the lexing, that the change removed. This file is never built: no target or package includes
// Scripts/fixtures.

import Foundation
import NetworkExtension

func mutations(_ object: NSObject, _ data: Data, _ selector: Selector) throws { // expect: dynamic
    // 1. A key path.
    _ = object.value(forKeyPath: "a.b") // expect: dynamic
    // 2. Opening a library to look up a symbol by name.
    _ = dlopen("/usr/lib/libSystem.dylib", RTLD_NOW) // expect: dynamic
    // 3. Binding a Swift function to a symbol by name (here, the process's end).
    // 4. Unarchiving a verdict from data.
    _ = try NSKeyedUnarchiver.unarchivedObject(ofClass: NEFilterNewFlowVerdict.self, from: data) // expect: dynamic
    _ = try NSKeyedUnarchiver.unarchivedArrayOfObjects( // expect: dynamic
        ofClass: NEFilterNewFlowVerdict.self, from: data)
    // 5. The runtime's function that sends a message by selector.
    _ = objc_msgSend // expect: dynamic
    // 6. The runtime's getters for a method's implementation, to call or to put elsewhere.
    _ = class_getMethodImplementation(NEFilterNewFlowVerdict.self, selector) // expect: dynamic
    _ = method_getImplementation // expect: dynamic
    // 7. Calling a selector on an object.
    _ = object.perform(selector) // expect: dynamic
}

// The name is refused everywhere as a binding by name; `exit` itself only in Filter/ and Shared/, where
// ../held/Shared/Bypasses.swift holds this line again.
@_silgen_name("exit") // expect: dynamic
func exitByName(_ status: Int32) -> Never

// 8. Block comments nest in Swift. The first version ended a comment at the first end marker, so the code after it
// was read as inside the comment, which here would hide the stopping verdict from it.
/* outer /* inner */ func nested() -> NEFilterNewFlowVerdict { .drop() } */ // expect: verdict
func afterNested() -> NEFilterNewFlowVerdict { .drop() } // expect: verdict

// 9. A regular expression literal written with hash marks holds a quote, which the first version's lexer took for the
// start of a string.
let literal = #/"/#
func afterLiteral() -> NEFilterNewFlowVerdict { .drop() } // expect: verdict
let literalAgain = #/"/#
