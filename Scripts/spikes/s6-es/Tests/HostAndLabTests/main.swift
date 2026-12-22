// SPDX-License-Identifier: Apache-2.0

import Darwin

// The test program that the spike's `test-lab` compiles in a temporary folder and runs there, with that folder as its
// one argument. It is made of Shared/, this folder, and the files of the host and the lab tool that start nothing, ask
// for nothing and open no window; test-lab names them. It is neither the host nor the lab tool, and `swift test` does
// not see this folder.
guard CommandLine.arguments.count == 2 else {
    fputs("usage: run by Scripts/spikes/s6-es/test-lab\n", stderr)
    exit(2)
}

var checker = Checker()
let folder = CommandLine.arguments[1]
LabTests.run(&checker, in: folder)
HostTests.run(&checker, in: folder)
print("\(checker.held) held, \(checker.failed) failed")
exit(checker.failed == 0 ? 0 : 1)
