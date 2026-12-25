// SPDX-License-Identifier: Apache-2.0

/// Gives whatever was begun its turn, for a test that says that nothing more happens.
///
/// `Task.yield` alone does not. What has a lower priority than the test, as the loop of the minutes has, can still wait
/// for its turn when the test looks, on a busy Mac above all, and the test would pass for the wrong reason. So this
/// waits for a turn at each priority that anything here is begun with: of two tasks with the same one, the first that
/// was made begins first. A few rounds, since what had its turn can begin something else.
func letOthersRun() async {
    for _ in 0 ..< 5 {
        await Task.yield()
        for priority in [TaskPriority.high, .medium, .utility] {
            await withCheckedContinuation { turn in
                // Its value is not awaited, which would lend it the test's own priority.
                Task(priority: priority) { turn.resume() }
            }
        }
    }
}
