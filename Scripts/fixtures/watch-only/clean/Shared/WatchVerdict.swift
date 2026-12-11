// SPDX-License-Identifier: Apache-2.0

// The guard of a clean spike for Scripts/check-watch-only: the first code of the file, and nothing in front of it.
#if !SIGHT_WATCH_ONLY
    #error("A clean spike is built with SIGHT_WATCH_ONLY.")
#endif

/// The only verdict there is.
enum WatchVerdict {
    case allow
}
