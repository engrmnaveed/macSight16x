// SPDX-License-Identifier: Apache-2.0

// For Scripts/check-watch-only: a folder whose one Swift file has no watch-only guard and nothing else wrong, so the
// check must report the folder and nothing more. Each near miss below must not count as the guard.
// expect-folder: guard

#if !SIGHT_WATCH_ONLY_ELSEWHERE
    #error("Not the guard: another condition.")
#endif

#if SIGHT_WATCH_ONLY
    let conditionTheOtherWayRound = true
#endif

// #if !SIGHT_WATCH_ONLY
// #error("Not the guard: a comment.")

let guardAsText = """
#if !SIGHT_WATCH_ONLY
#error("Not the guard: text.")
"""
