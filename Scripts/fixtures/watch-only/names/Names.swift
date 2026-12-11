// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// One line for each name Scripts/check-watch-only refuses, in the order of its lists, each held once in code and
// marked with the rule that must report it. A name added to a list is added here, or the check's self-test fails.
// This file is never built: no target or package includes Scripts/fixtures.

// Verdicts, actions and providers that can stop or hold a flow, or ask for its data.
func verdictNames() {
    _ = drop // expect: verdict
    _ = dropVerdict // expect: verdict
    _ = pause // expect: verdict
    _ = pauseVerdict // expect: verdict
    _ = needRules // expect: verdict
    _ = needRulesVerdict // expect: verdict
    _ = remediateVerdict // expect: verdict
    _ = URLAppendStringVerdict // expect: verdict
    _ = resumeFlow // expect: verdict
    _ = updateFlow // expect: verdict
    _ = update // expect: verdict
    _ = NEFilterActionDrop // expect: verdict
    _ = NEFilterActionRemediate // expect: verdict
    _ = NEFilterControlVerdict // expect: verdict
    _ = NEFilterRemediationVerdict // expect: verdict
    _ = delay // expect: verdict
    _ = delayCurrentPacket // expect: verdict
    _ = NEFilterPacketProvider // expect: verdict
    _ = packetHandler // expect: verdict
    _ = filterPackets // expect: verdict
    _ = disableEncryptedDNSSettings // expect: verdict
    _ = NEDNSProxyProvider // expect: verdict
    _ = NEDNSSettingsManager // expect: verdict
    _ = NEVPNManager // expect: verdict
    _ = filterDataVerdict // expect: verdict
    _ = dataVerdictWithPassBytes // expect: verdict
    _ = passBytes // expect: verdict
    _ = peekBytes // expect: verdict
    _ = peekInboundBytes // expect: verdict
    _ = peekOutboundBytes // expect: verdict
}

// Ways to reach one without naming it.
func dynamicNames() {
    typealias Alias = Int // expect: dynamic
    _ = NSSelectorFromString // expect: dynamic
    _ = NSClassFromString // expect: dynamic
    _ = NSProtocolFromString // expect: dynamic
    _ = Selector // expect: dynamic
    _ = NSExpression // expect: dynamic
    _ = NSPredicate // expect: dynamic
    _ = NSInvocation // expect: dynamic
    _ = NSMethodSignature // expect: dynamic
    _ = perform // expect: dynamic
    _ = performSelector // expect: dynamic
    _ = forKey // expect: dynamic
    _ = forKeyPath // expect: dynamic
    _ = forKeys // expect: dynamic
    _ = forUndefinedKey // expect: dynamic
    _ = valueForKeyPath // expect: dynamic
    _ = setValuesForKeys // expect: dynamic
    _ = dictionaryWithValues // expect: dynamic
    _ = ObjectiveC // expect: dynamic
    _ = method_exchangeImplementations // expect: dynamic
    _ = dlopen // expect: dynamic
    _ = load // expect: dynamic
    _ = loadUnaligned // expect: dynamic
    _ = principalClass // expect: dynamic
    _ = CFBundleGetFunctionPointerForName // expect: dynamic
    _ = CFBundleLoadExecutable // expect: dynamic
    _ = _silgen_name // expect: dynamic
    _ = _cdecl // expect: dynamic
    _ = _extern // expect: dynamic
    _ = unsafeBitCast // expect: dynamic
    _ = unsafeDowncast // expect: dynamic
    _ = NSKeyedUnarchiver // expect: dynamic
    _ = NSUnarchiver // expect: dynamic
    _ = NSKeyedArchiver // expect: dynamic
    _ = NSCoder // expect: dynamic
    _ = NSCoding // expect: dynamic
    _ = NSSecureCoding // expect: dynamic
    _ = unarchivedObject // expect: dynamic
    _ = decodeObject // expect: dynamic
}

// Ways to hang or end the filter.
func holdNames() {
    _ = fatalError // expect: hold
    _ = preconditionFailure // expect: hold
    _ = exit // expect: hold
    _ = _exit // expect: hold
    _ = quick_exit // expect: hold
    _ = abort // expect: hold
    _ = kill // expect: hold
    _ = killpg // expect: hold
    _ = pthread_kill // expect: hold
    _ = sleep // expect: hold
    _ = usleep // expect: hold
    _ = nanosleep // expect: hold
    _ = sigsuspend // expect: hold
    _ = DispatchSemaphore // expect: hold
    _ = DispatchGroup // expect: hold
    _ = dispatch_semaphore_wait // expect: hold
    _ = NSCondition // expect: hold
    _ = NSConditionLock // expect: hold
    _ = pthread_cond_wait // expect: hold
}

// Spellings that are not names.
func spellings() {
    _ = #selector(x) // expect: dynamic
    _ = com.apple.networkextension.filter-packet // expect: verdict
    _ = NEFilterAction.init // expect: dynamic
    _ = NEFilterNewFlowVerdict() // expect: dynamic
    _ = Generic.init // expect: dynamic
}
