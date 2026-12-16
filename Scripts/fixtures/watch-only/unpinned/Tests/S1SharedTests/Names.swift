// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// One line for each name and spelling that Scripts/check-watch-only refuses in the tests only, in the order of its
// lists, each marked with the rule that must report it: starting a program, asking for a system extension's activation
// or the filter's configuration, and ending another process. A name added to a list is added here, or the check's
// self-test fails. This file is never built: no target or package includes Scripts/fixtures.

import Foundation

func testNames() {
    _ = Process // expect: tests
    _ = NSTask // expect: tests
    _ = posix_spawn // expect: tests
    _ = execv // expect: tests
    _ = fexecve // expect: tests
    _ = vfork // expect: tests
    _ = fork // expect: tests
    _ = forkpty // expect: tests
    _ = popen // expect: tests
    _ = wordexp // expect: tests
    _ = NSWorkspace // expect: tests
    _ = LSOpenCFURLRef // expect: tests
    _ = openApplication // expect: tests
    _ = launchApplication // expect: tests
    _ = SMAppService // expect: tests
    _ = SMJobBless // expect: tests
    _ = NSAppleScript // expect: tests
    _ = OSAScript // expect: tests
    _ = NSUserUnixTask // expect: tests
    _ = executableURL // expect: tests
    _ = launchPath // expect: tests
    _ = launchctl // expect: tests
    _ = osascript // expect: tests
    _ = systemextensionsctl // expect: tests
    _ = AuthorizationExecuteWithPrivileges // expect: tests
    _ = OSSystemExtensionRequest // expect: tests
    _ = NEFilterManager // expect: tests
    _ = NEFilterProviderConfiguration // expect: tests
    _ = kill // expect: tests
    _ = killpg // expect: tests
    _ = pthread_kill // expect: tests
    _ = sigqueue // expect: tests
    _ = signal // expect: tests
    _ = raise // expect: tests
    _ = SIGKILL // expect: tests
    _ = system("true") // expect: tests
}

// The names and the spelling that ask for a flow's data, refused in a test as in every file but the filter's one data
// helper (Filter/DataVerdicts.swift, by its exception).
func dataVerdicts() {
    _ = NEFilterDataVerdict(passBytes: 1, peekBytes: 0) // expect: verdict, dynamic, value
    _ = NEFilterNewFlowVerdict.filterDataVerdict // expect: verdict, value
    _ = peekInboundBytes + peekOutboundBytes // expect: verdict
    _ = dataVerdictWithPassBytes // expect: verdict
}

// The word system in a comment, and the lab's and the host's own names, stay allowed in a test's text: the system.
