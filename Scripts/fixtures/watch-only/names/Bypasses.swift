// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Every way found, in review, to get a verdict that stops or holds a flow past the first version of
// Scripts/check-watch-only. Each is real Swift that typechecks against the macOS SDK, and each line that holds a
// refused name is marked with the rule that must report it. The check reads the raw text, so a name is refused
// wherever it stands, and the ones that name nothing (an alias, a generic, a runtime call, a swizzle) are refused by
// what they do.
// This file is never built: no target or package includes Scripts/fixtures.

import Darwin
import Foundation
import Network
import NetworkExtension
import ObjectiveC // expect: dynamic

// 1. A type alias, then the raw value of NEFilterAction's stopping case.
typealias Act = NEFilterAction // expect: dynamic
func b01() -> NEFilterSettings? {
    guard let action = Act(rawValue: 2) else { return nil } // expect: dynamic
    return NEFilterSettings(rules: [], defaultAction: action)
}

// 2. A generic over RawRepresentable.
func make<T: RawRepresentable>(_: T.Type, _ raw: T.RawValue) -> T? { T(rawValue: raw) } // expect: dynamic
func b02() -> NEFilterAction? { make(NEFilterAction.self, 2) }

// 3. Bytes loaded as the enumeration, with no cast.
func b03() -> NEFilterAction { withUnsafeBytes(of: 2) { $0.load(as: NEFilterAction.self) } } // expect: dynamic

// 4. An expression calls a class method named in a string; and the same with the name split, which no list sees.
func b04() -> NEFilterNewFlowVerdict? {
    NSExpression(forFunction: NSExpression(forConstantValue: NEFilterNewFlowVerdict.self), // expect: dynamic
                 selectorName: "dropVerdict", arguments: []) // expect: verdict
        .expressionValue(with: nil, context: nil) as? NEFilterNewFlowVerdict
}
func b04Split() -> Any? {
    NSExpression(forFunction: NSExpression(forConstantValue: NEFilterNewFlowVerdict.self), // expect: dynamic
                 selectorName: "dr" + "opVerdict", arguments: [])
        .expressionValue(with: nil, context: nil)
}

// 5. An expression evaluating a key path built from a format string.
func b05() -> NEFilterNewFlowVerdict? {
    NSExpression(format: "pauseVerdict") // expect: dynamic, verdict
        .expressionValue(with: NEFilterNewFlowVerdict.self, context: nil) as? NEFilterNewFlowVerdict
}

// 6. Key-value coding through a name the first version did not hold.
func b06() -> Any? {
    let object = NEFilterNewFlowVerdict.self as AnyObject
    return object.dictionaryWithValues(forKeys: ["dropVerdict"])["dropVerdict"] // expect: dynamic, verdict
}

// 7. Key-value coding that sets private state on an allow verdict.
func b07() -> NEFilterNewFlowVerdict {
    let verdict = NEFilterNewFlowVerdict.allow()
    verdict.setValuesForKeys(["drop": true]) // expect: dynamic, verdict
    return verdict
}

// 8. Swizzle allow and the stopping verdict: every later allow is a stop.
func b08() {
    let cls: AnyClass = NEFilterNewFlowVerdict.self
    if let one = class_getClassMethod(cls, sel_registerName("allowVerdict")), // expect: dynamic
       let two = class_getClassMethod(cls, sel_registerName("dropVerdict")) { // expect: dynamic, verdict
        method_exchangeImplementations(one, two) // expect: dynamic
    }
}

// 9. Replace the implementation of allowVerdict with another method's.
func b09() {
    let cls = NEFilterNewFlowVerdict.self
    guard let meta = object_getClass(cls), // expect: dynamic
          let other = class_getClassMethod(cls, sel_registerName("dropVerdict")) // expect: dynamic, verdict
    else { return }
    class_replaceMethod(meta, sel_registerName("allowVerdict"), method_getImplementation(other), nil) // expect: dynamic
}

// 10. A call on the main thread with a selector made from a string.
func b10() {
    (NEFilterNewFlowVerdict.self as AnyObject).performSelector( // expect: dynamic
        onMainThread: sel_registerName("pauseVerdict"), with: nil, waitUntilDone: true) // expect: dynamic, verdict
}

// 11. A class looked up by its name at run time, by the runtime's own function.
func b11() -> AnyClass? { objc_getClass("NEFilterNewFlowVerdict") as? AnyClass } // expect: dynamic

// 12. Code loaded at run time from a bundle.
func b12() -> Bool { Bundle(path: "/tmp/x.bundle")?.load() ?? false } // expect: dynamic

// 13. A function pointer by name through CoreFoundation.
func b13() -> UnsafeMutableRawPointer? {
    CFBundleGetFunctionPointerForName(CFBundleGetMainBundle(), "objc_msgSend" as CFString) // expect: dynamic
}

// 14. A data verdict that passes nothing and asks for more than will ever come: the flow's bytes are held.
func b14() -> NEFilterDataVerdict { NEFilterDataVerdict(passBytes: 0, peekBytes: Int.max) } // expect: dynamic, verdict

// 15. A new-flow verdict that asks for the data, so that b14's verdict applies.
func b15() -> NEFilterNewFlowVerdict {
    .filterDataVerdict(withFilterInbound: true, peekInboundBytes: Int.max, filterOutbound: true, // expect: verdict
                       peekOutboundBytes: Int.max) // expect: verdict
}

// 16. A packet provider that delays every packet and never allows it.
final class Holder: NEFilterPacketProvider { // expect: verdict
    override func startFilter(completionHandler: @escaping (Error?) -> Void) {
        packetHandler = { _, _, _, _, _ in .delay } // expect: verdict
        completionHandler(nil)
    }
}

// 17. A crash in the path where a flow waits: flows that are not decided yet are stopped while the system relaunches.
func b17(_ flow: NEFilterFlow) -> NEFilterNewFlowVerdict {
    // swiftlint:disable:next no_fatal_error
    if flow.direction == .inbound { fatalError("boom") } // expect: hold
    return .allow()
}

// 18. A hang in that path: every new flow waits.
func b18() -> NEFilterNewFlowVerdict {
    DispatchSemaphore(value: 0).wait() // expect: hold
    return .allow()
}

// 19. A nap in that path.
func b19() -> NEFilterNewFlowVerdict {
    Thread.sleep(forTimeInterval: 30) // expect: hold
    return .allow()
}

// 20. The end of the process in that path.
func b20() -> NEFilterNewFlowVerdict {
    exit(0) // expect: hold
}

// 21. A system-wide DNS change from the host's manager.
func b21() { NEFilterManager.shared().disableEncryptedDNSSettings = true } // expect: verdict

// 22. Packet filtering turned on in the host's configuration (it pairs with 16).
func b22(_ configuration: NEFilterProviderConfiguration) { configuration.filterPackets = true } // expect: verdict

// 23. A selector made through an alias of the runtime's own type.
typealias Sel = ObjectiveC.Selector // expect: dynamic
func b23() -> Sel { Sel(("dropVerdict")) } // expect: verdict

// 24. A rule whose action comes from a stored closure over a raw value.
func b24() -> NEFilterRule? {
    let actionMaker: (Int) -> NEFilterAction? = NEFilterAction.init(rawValue:) // expect: dynamic
    guard let stop = actionMaker(2) else { return nil }
    let rule = NENetworkRule(remoteNetworkEndpoint: nil, remotePrefix: 0, localNetworkEndpoint: nil, localPrefix: 0,
                             protocol: .any, direction: .any)
    return NEFilterRule(networkRule: rule, action: stop)
}

// 25. The same initializer, referred to without its label.
func b25() -> NEFilterAction? {
    let maker: (Int) -> NEFilterAction? = NEFilterAction.init // expect: dynamic
    return maker(2)
}

// 26. Caught from the first version on: the plain spelling.
func b26() -> NEFilterNewFlowVerdict { .drop() } // expect: verdict

// 27. A bare-slash regular expression literal (on by default in Swift 6) holding a quote made the first version's
// lexer think a string had opened, so that the code after it was never read.
let quote = /"/
func hidden() -> NEFilterNewFlowVerdict { .drop() } // expect: verdict
let quoteAgain = /"/

// 28. A swizzle with a block: no name of the first version's lists.
func swizzleWithBlock() {
    let block: @convention(block) (AnyObject) -> NEFilterNewFlowVerdict = { _ in
        NEFilterNewFlowVerdict.filterDataVerdict(withFilterInbound: true, peekInboundBytes: 1 << 30, // expect: verdict
                                                 filterOutbound: true, peekOutboundBytes: 1 << 30) // expect: verdict
    }
    if let meta = object_getClass(NEFilterNewFlowVerdict.self) { // expect: dynamic
        class_replaceMethod(meta, sel_registerName("allowVerdict"), // expect: dynamic
                            imp_implementationWithBlock(block), "@@:") // expect: dynamic
    }
}

// 29. A raw value through a generic function value rather than a call.
func b29<T: RawRepresentable>(_: T.Type) -> (T.RawValue) -> T? { T.init } // expect: dynamic

// 30. A type alias of a Network Extension type spread over lines.
typealias Moves = // expect: dynamic
    [NEFilterAction]

// 31. A verdict class built with its own initializer, which is no verdict the system gave.
func b31() -> NEFilterNewFlowVerdict { NEFilterNewFlowVerdict.init() } // expect: dynamic
func b32() -> NEFilterNewFlowVerdict { NEFilterNewFlowVerdict() } // expect: dynamic
