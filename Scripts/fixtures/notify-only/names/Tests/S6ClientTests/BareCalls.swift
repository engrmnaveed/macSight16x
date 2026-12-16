// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Every C function no test may call, called and kept bare, one to a line, for the self-test of Scripts/check-notify-
// only: each line must give exactly the finding it marks, with the name as its text, so that a name taken out of a
// list, or a pattern made narrower, is noticed. This file is never built: no target or package includes
// Scripts/fixtures.

import Darwin

func calls0() {
    _ = fork(0)  // expect: spawn=fork(
    let kept = (fork)  // expect: spawn=fork
    _ = system(0)  // expect: spawn=system(
    let kept = (system)  // expect: spawn=system
    _ = daemon(0)  // expect: spawn=daemon(
    let kept = (daemon)  // expect: spawn=daemon
    _ = raise(0)  // expect: signal=raise(
    let kept = (raise)  // expect: signal=raise
}
