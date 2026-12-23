# GPU source

Ticket M1-07, requirement VIT-7 in [`PRD.md`](../../product/PRD.md). The code is in [`Packages/SightVitals/Sources/SightVitals/GPU/`](../../../Packages/SightVitals/Sources/SightVitals/GPU/), the tests in `Packages/SightVitals/Tests/SightVitalsTests/GPU/`. The source plugs into the sampler framework of [`architecture.md`](../architecture.md) §6. It is in the app's list of sources ([README.md](README.md)).

**`GPUSource`**, id `gpu`, reads how busy the Mac's GPU is and how much memory it is using. No documented interface gives either, so both come from **undocumented keys of a registry entry** (§2), which decision #42 (group A) in [`../../decisions.md`](../../decisions.md) allows, after spike S2 ([`../spikes/S2-sensors.md`](../spikes/S2-sensors.md) §4.5).

Measured on 23 December 2026 on one Mac with Apple silicon, macOS 27.2.1, release build, while the Mac was very busy with other builds. **Verify** marks what was not tested here.

## 1. Metrics

| Name | Unit | Meaning | From |
|---|---|---|---|
| `gpu.usage` | share, 0 to 1 | How busy the GPU is, as its driver reports it | `Device Utilization %` ÷ 100 |
| `gpu.memory.used` | bytes | The memory the GPU is using, as its driver reports it. The GPU in Apple silicon has no memory of its own, so this is part of the Mac's memory, not an addition to it | `In use system memory` |

Neither has an instance: a Mac with Apple silicon has one GPU.

- **Zero is a reading** for both: an idle GPU is 0% busy. S2 once saw 0% three times in a row.
- **A percentage outside 0 to 100 is unknown**, not cut to fit, and so is memory below zero or above the memory the Mac has, which the GPU shares. An undocumented key that gives an impossible figure now means something else. A change of unit that still lands in range passes unseen: memory in kilobytes would read as a small figure that anyone could believe. The load of §4 is what would show it.
- **Rule:** standard, every second while watched and every five seconds otherwise, so that the history (VIT-8) has no hole when nobody looks.

## 2. What is read, and what makes sure of it

One entry of the I/O registry: the GPU driver's. The call that reads it is public (`IOKit/IOKitLib.h`), and so is the name of the class, `IOAccelerator` (`kIOAcceleratorClassName` in `IOKit/graphics/IOAccelClientConnect.h`). It is the generic class, so the entry is found whatever name the chip's own class has. The keys are not documented.

| Asked for | Where |
|---|---|
| The class `IOAccelerator` | The registry |
| `PerformanceStatistics` | The entry |
| `Device Utilization %`, `In use system memory` | The dictionary under that key |

**Nothing else is asked for, and tests hold the source to it:**

- `GPUSourceTests` runs the source through its whole life (found, lost, found again) on a registry that notes every class and every key, at both levels. It meets each key present, zero, far above any real figure, of the wrong type and missing, in every combination, so a key asked for only when another is missing is seen too. Any other class or key fails it, and so does listing an entry's keys.
- That registry stands in for `DeviceRegistry.swift`, the file that makes the calls, so the test cannot see what that file might ask for by itself. The file holds no class and no key: `DeviceRegistryTests` reads its code and fails if it holds any text, any system constant but the port and the allocator, or any use of IOKit but one search for the class it was given and one read of the key it was given.
- A source could still ask `DeviceRegistry` itself, past the stand-in. So the same tests fail if any code of the package names it, but for the two lines that hand it to the battery's reader and to this source as it is.
- They fail too if another file of the package calls the registry, apart from the reader of drives. Nothing stands in for the registry there, so its code is held to the one class and the eight documented keys it reads ([disk.md](disk.md)).
- `Scripts/check-imports.swift` lists the IOKit functions each of those two files may use and refuses all others there, among them a copy of a whole entry and a write. Every other file of the package may use only the documented power sources interface.

These tests and that script read the sources of the `SightVitals` target and nothing else. They would not see another package that called the registry, or a source that ran a system tool to read it. Neither exists today.

The registry hands over the dictionary under `PerformanceStatistics` whole. It holds the GPU's own counters. Only the two keys are taken from it, and the rest is dropped at the end of the read.

## 3. When the statistics are not there

| What a look finds | What the source does |
|---|---|
| Both keys | Covers both metrics |
| One key | Covers that metric. If the other appears later, the source asks to be asked again |
| No entry, no statistics, or neither key | A read fails and leaves a gap. A request looks three times, a quarter of a second apart, and then reports `interfaceMissing`; the sampler asks again every minute |
| The same, after a request in this run has found them | The last answer stands and the reads leave gaps, until the statistics are back or the run ends. The GPU is part of the chip and does not leave, so one bad look proves nothing (decision #30 d) |

The registry does not say why it found nothing, so a failed search and a missing entry look the same. That is why a request looks three times.

Continuous integration runs on a virtual Mac, whose GPU may publish no statistics. The tests on the live system hold there either way.

## 4. Do the figures mean what their names say?

Spike S2 left this open: it never put a load on the GPU. The measurement test (§5) does, for about three seconds, with 512 MiB of memory and arithmetic over it, and compares medians of nine reads:

| Run | Usage before | during | after | Rise in memory when the load began, over what the load took | Fall when it ended |
|---|---|---|---|---|---|
| Light load | 20% | 36% | 22% | 0.93 | 1.06 |
| Heavier load | 42% | 87% | 32% | 1.17 | 1.31 |
| Heavier load, a later run | 33% | 89% | 33% | 0.89 | 1.10 |

- **Usage follows the GPU's work.**
- **The memory figure is in bytes and counts memory in use**: it rises by about what the test takes, and falls by about as much when the test lets go. The rest of the change is other apps, whose use of the GPU is in both figures. So the test's limits are wide, half to one and a half times: it shows that the unit and the meaning are right, not how exact the figure is.
- **Over what time the driver averages the usage is not known.** Two reads close together can differ a great deal.

## 5. Cost

| Path | CPU per read | Share of one core at 1 s | at 5 s |
|---|---|---|---|
| One read a second, as the sampler makes them | 0.15 ms | 0.015% | 0.003% |
| 2,000 reads in a row | 0.03 ms | — | — |

A read right after another costs a fifth of one that comes a second later, so the first row is the one to plan with. S2 measured 0.32 ms with four more keys. A read takes 0.15 ms of wall time, so it runs where it is called and not on an `OffPoolReader`.

```
SIGHT_MEASURE=gpu swift test -c release -Xswiftc -enable-testing \
  --package-path Packages/SightVitals --filter GPUMeasurementTests
```

It runs the load of §4 too. Metal makes the load and reads nothing.

## 6. Left out

| Figure | Source | Why it is left out |
|---|---|---|
| GPU time per process | Children of the same entry | Decision #42 allows it only while it is on screen, and no screen shows it: System's GPU panel (B16) has the GPU's use and nothing of its processes |
| The GPU's power | IOReport (decision #42 D) | Two channels carry the GPU's name and disagreed in S2 (1.82 W and 0.82 W). It waits for a load that shows which is right |
| Renderer and tiler use, allocated memory, number of cores | The same entry | No requirement asks for them |

## 7. **Verify** items

- **Verify** by a person, on the test Mac: `gpu.usage` against Activity Monitor's GPU History window (Window, GPU History) while something keeps the GPU busy, such as a full-screen 3D scene. The two should rise and fall together. An exact match is not expected, since neither says over what time it averages.
- **Verify** on every new chip and macOS release: that the two keys are there. The measurement test fails with a sentence that says so when they are not.
