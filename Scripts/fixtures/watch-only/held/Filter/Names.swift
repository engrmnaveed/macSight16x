// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// One line for each name that Scripts/check-watch-only refuses as a way to hang or end the filter, in the order of its
// list, each held once in code and marked with the rule that must report it. These are refused in Filter/ and Shared/
// only, the folders the filter's target compiles: the same names stand unmarked in ../Host, ../Tests and ../Lab, where
// they are allowed. A name added to the list is added here, or the check's self-test fails. This file is never built:
// no target or package includes Scripts/fixtures.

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
