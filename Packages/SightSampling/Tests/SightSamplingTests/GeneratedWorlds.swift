// SPDX-License-Identifier: Apache-2.0

/// Makes a suite's generated worlds, once for all its tests, in a task that gives way after each one (`Task.yield()`).
///
/// The worlds take seconds to minutes. Made where a `static let` is first read, they would hold one thread for as long,
/// and every other test that reads them would hold one more while it waits: on a machine with few cores, all of them. A
/// test that awaits this task holds none, so the tests beside it, some of which only wait for something to happen, go
/// on meanwhile.
func makeWorlds<World: Sendable>(
    _ seeds: Range<UInt64>,
    _ make: @escaping @Sendable (UInt64) -> World
) -> Task<[World], Never> {
    Task {
        var worlds: [World] = []
        for seed in seeds {
            worlds.append(make(seed))
            await Task.yield()
        }
        return worlds
    }
}
