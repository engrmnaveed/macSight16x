// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// The names and spellings Scripts/check-notify-only refuses everywhere, tests included, one rule to a line: no test may
// run a program, load code or find a function by name. This file is never built: no target or package includes
// Scripts/fixtures.

// NSTask posix_spawnp vfork execve fexecve popen pclose NSWorkspace LSOpenCFURLRef openApplication  // expect: spawn
// launchApplication SMAppService SMJobBless NSAppleScript OSAScript NSUserUnixTask executableURL  // expect: spawn
// launchPath eslogger launchctl osascript systemextensionsctl  // expect: spawn
// dlsym NSClassFromString NSSelectorFromString NSProtocolFromString Selector NSInvocation  // expect: loading
// NSMethodSignature perform performSelector ObjectiveC class_getMethodImplementation  // expect: loading
// CFBundleGetFunctionPointerForName CFBundleLoadExecutable _silgen_name _cdecl _extern  // expect: loading
// _dynamicReplacement NSExpression NSPredicate valueForKey forKey forKeyPath setValuesForKeys  // expect: loading
// NSEndpointSecurityEarlyBoot  // expect: earlyboot
// fork(x) system(x)  // expect: spawn
// #selector(x)  // expect: loading
