# Memory source

Ticket M1-03, requirement VIT-2 in [`PRD.md`](../../product/PRD.md). The source's identifier is `memory`. Code is in `Packages/SightVitals/Sources/SightVitals/Memory/`, tests in `Packages/SightVitals/Tests/SightVitalsTests/Memory/`. How sources plug into the sampler is in [`architecture.md`](../architecture.md) §6.

Measured on 4 December 2026 on one Mac: Apple M5 Pro, macOS 27.2.1, other work running. Figures from one machine on one day: treat them as sizes, not constants.

## 1. Metrics

Every metric has one value per Mac, so none has a `MetricInstance`. Coverage is `exact` for all of them: the system reports each one. A reading the source did not get this time is `.unknown(.notReported)`.

| Name | Unit | Meaning | Matches |
|---|---|---|---|
| `memory.used` | bytes | Memory in use | Activity Monitor, "Memory Used" |
| `memory.app` | bytes | Memory apps hold for themselves | Activity Monitor, "App Memory" |
| `memory.wired` | bytes | Memory that cannot be compressed or paged out | Activity Monitor, "Wired Memory" |
| `memory.compressed` | bytes | Memory holding compressed pages | Activity Monitor, "Compressed" |
| `memory.cached` | bytes | Memory the system can take back at once | Activity Monitor, "Cached Files" |
| `memory.free` | bytes | Memory holding nothing | `vm_stat`, "Pages free" |
| `memory.used.share` | fraction, 0 to 1 | `memory.used` over physical memory | — |
| `memory.swap.used` | bytes | Swap in use | Activity Monitor, "Swap Used"; `sysctl vm.swapusage`, "used" |
| `memory.swap.total` | bytes | Swap space set up now; 0 while there is none | `sysctl vm.swapusage`, "total" |
| `memory.pressure` | state | 0 normal, 1 warning, 2 critical (`MemoryPressure`) | Activity Monitor's pressure graph: green, yellow, red |

The machine's physical memory is a fact, not a metric: `MemorySource.facts()` returns a `MemoryFacts` with `physicalMemory` in bytes, read on request. Activity Monitor's "GB" are binary (1 GB is 1,073,741,824 bytes), as `SightFormatter.memorySize(_:)` counts them.

## 2. Where each figure comes from

Every call is declared in a public header of the macOS SDK. Nothing undocumented is used.

| Call | Header | Gives |
|---|---|---|
| `host_statistics64(host, HOST_VM_INFO64, …)` | `mach/mach_host.h`; the structure `vm_statistics64` in `mach/vm_statistics.h` | Page counts: `free_count`, `speculative_count`, `wire_count`, `internal_page_count`, `external_page_count`, `purgeable_count`, `compressor_page_count` |
| `host_page_size` | `mach/mach_host.h` | The size of the pages those counts are in (16,384 bytes here) |
| `sysctl` with `CTL_HW`, `HW_MEMSIZE` (`hw.memsize`) | `sys/sysctl.h`; `sysctl(3)` | Physical memory in bytes |
| `sysctl` with `CTL_VM`, `VM_SWAPUSAGE` (`vm.swapusage`) | `sys/sysctl.h`, `struct xsw_usage` | Swap total and used, in bytes |
| `DispatchSource.makeMemoryPressureSource` | `dispatch/source.h`, `DISPATCH_SOURCE_TYPE_MEMORYPRESSURE` | Changes of the pressure level |

The fields the source reads were all in revision 1 of `vm_statistics64`. The reader asks for the whole structure the SDK declares, and fails the read if the kernel fills fewer words than reach `internal_page_count`.

## 3. Formulas

With `p` the page size and `P` physical memory in bytes:

| Metric | Formula |
|---|---|
| used | `P − (free_count + external_page_count) × p` |
| app | `(internal_page_count − purgeable_count) × p` |
| wired | `wire_count × p` |
| compressed | `compressor_page_count × p` |
| cached | `(external_page_count + purgeable_count) × p` |
| free | `(free_count − speculative_count) × p` |
| used share | `used ÷ P` |
| swap used, swap total | `xsu_used`, `xsu_total` |

A figure whose formula would go below zero or overflow is `.unknown(.notReported)`, never clamped to zero. Memory figures are levels, not rates: the source keeps no previous snapshot and does not use the read's elapsed time.

How the parts relate:

- **App and cached** split the anonymous and file-backed pages between them: `app + cached = (internal_page_count + external_page_count) × p`.
- **Used, free and cached** together are physical memory, less speculative pages, plus purgeable pages: purgeable pages are in both used and cached, as Activity Monitor counts them (its "Memory Used" and "Cached Files", with the free pages, add up to more than its "Physical Memory" by about the purgeable amount).
- **Used is more than app, wired and compressed together.** `used − (app + wired + compressed)` is the physical memory in none of the page lists the structure counts, plus purgeable pages, less speculative pages. The rest of this section is about that difference.

### 3.1 Which "used"

The ticket gave "memory used is app memory plus wired plus compressed", and said to follow Activity Monitor where definitions differ. On this Mac they differ. Activity Monitor's "Memory Used" was 2.1 to 2.4% of physical memory above the sum of its own App Memory, Wired Memory and Compressed figures, in all three samples (§4). The formula in §3 matched it within 0.04 percentage points; app plus wired plus compressed would have read 2.2 to 2.6 points low, outside the ticket's 2% tolerance. So `memory.used` follows Activity Monitor.

What the difference is made of, on this Mac:

| Part | Share of physical memory | Note |
|---|---|---|
| Pages in none of the counted lists | 1.87% | The same in every sample: physical memory less free, active, inactive, wired and compressor pages |
| Purgeable pages | 0.31 to 0.60% | Counted in used, and again in cached |
| Less speculative pages | −0.02 to −0.20% | Already inside `free_count` |

What the uncounted pages hold is not documented. This Mac reports memory-tagging storage in the newer fields of the structure (3.1% of physical memory set aside for it, of which 0.4% held tags); that accounts for part of it at most. Whether Activity Monitor on earlier macOS versions showed "Memory Used" equal to the three parts was not checked here.

For screens: the A7b memory dropdown draws app, wired and compressed, with "the rest available". With this definition, used is more than those three parts, so a screen that shows both needs a fourth part or wording for it.

### 3.2 Free

Activity Monitor does not show free memory, so free follows `vm_stat`, whose "Pages free" is `free_count − speculative_count`. `mach/vm_statistics.h` says speculative pages are already counted in `free_count`: they hold data read ahead from disk that nobody has used yet. Counting them as free as well would have read 0.02 to 0.20% of physical memory higher here, and counted them in both free and cached.

### 3.3 Pressure

The documented route is the dispatch memory-pressure source. It reports **changes** only: the header says the condition "has returned to normal", "has changed to warning", "has changed to critical". No public header or Apple document gives the level at the moment the source starts, so `memory.pressure` is `.unknown(.notReported)` until the level first changes after the source is made. On a Mac that stays at normal, that can be for as long as the app runs (§6).

- The watcher lives as long as the `MemorySource`. Its handler runs on a shared utility queue and only stores the level under a lock; a read takes the latest level.
- A source joins every event since its handler last ran into one mask. A mask with more than one level means the level changed more than once and the order is lost: the level is unknown until the next event. Never the worse of the two, never the last bit.

## 4. Compared with the system

Two paired samples, taken while the Mac was busy with other work. Each pair is Activity Monitor's Memory tab, read from a screenshot, and the formulas of §3 run on fresh counters within the same second. Activity Monitor updates on its own schedule, so its figures can be a few seconds older. Figures are shares of physical memory, so the Mac's memory size is left out, as in spike S2; Activity Monitor shows two decimals of a gigabyte, about 0.02 points here.

| Figure | Activity Monitor (A) | Source (A) | Difference | Activity Monitor (B) | Source (B) | Difference |
|---|---|---|---|---|---|---|
| Memory Used | 85.10% | 85.06% | −0.04 | 85.19% | 85.17% | −0.02 |
| App Memory | 41.83% | 41.90% | +0.07 | 42.48% | 42.38% | −0.10 |
| Wired Memory | 13.04% | 12.87% | −0.17 | 12.88% | 12.89% | +0.01 |
| Compressed | 27.94% | 27.93% | −0.01 | 27.75% | 27.75% | 0.00 |
| Cached Files | 14.81% | 14.92% | +0.11 | 14.58% | 14.67% | +0.09 |
| Swap Used | 11.60% | 11.61% | +0.01 | 11.60% | 11.61% | +0.01 |
| *App + wired + compressed, for comparison* | | *82.70%* | *−2.40* | | *83.02%* | *−2.17* |

The largest difference in the four figures the ticket names is 0.17 points (wired, sample A), against a tolerance of 2. Cached files read about 0.1 points above Activity Monitor in both samples; the cause was not found, and it is inside the tolerance. A third pair, taken first and without the formula for used, agreed on app, wired, compressed and cached within 0.25 points; there app plus wired plus compressed was 2.63 points below Activity Monitor's "Memory Used".

The other tools, run in the same second as the source:

- **`vm_stat`**: its "Pages free" was 37,983 against `free_count − speculative_count` = 37,986 a moment earlier. Its "Pages wired down", "File-backed pages", "Anonymous pages" and "Pages occupied by compressor" are the same counters as `wire_count`, `external_page_count`, `internal_page_count` and `compressor_page_count`, and agreed to within the change between two calls.
- **`sysctl vm.swapusage`**: the same structure the source reads; used and total equal to the byte. Activity Monitor's "Swap Used" matched (5,704.81 MB is 5.57 GB in binary units).
- **`memory_pressure`**, run without `sudo`: prints page counts and "System-wide memory free percentage" (58 to 60% here), not the pressure level. Activity Monitor's graph was green throughout. The source reported pressure as unknown, as designed, because the level did not change during the samples.

## 5. Cost

One read of `sample(context:)` makes four system calls (`host_page_size`, `sysctl` twice, `host_statistics64`) and applies the formulas. Measured with the release build (`MemoryCostTests`): 60 reads one second apart, as the sampler reads a watched source, each timed on the wall clock (`ContinuousClock`) and in the calling thread's CPU time (`clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)`).

| Call | Calls | Mean wall time | Median | 99th percentile | Mean CPU time |
|---|---|---|---|---|---|
| Reader, one call a second (fresh) | 60 | 13.2 µs | 13.0 µs | 27.1 µs | 14.8 µs |
| Reader, back to back (mostly cached, below) | 20,000 | 1.2 µs | 1.2 µs | 1.5 µs | 1.3 µs |
| Formulas alone | 20,000 | 0.45 µs | 0.29 µs | 0.38 µs | 0.44 µs |
| Physical memory alone (`facts()`) | 20,000 | 0.40 µs | 0.25 µs | 0.42 µs | 0.39 µs |

That is 0.0015% of one core at one read a second and 0.0003% at one every five seconds. Nothing in a read blocks, so it runs where it is called, on the cooperative pool.

**The kernel caches `host_statistics64` for frequent callers.** Back to back, 20 calls with fresh memory touched between them returned the same figures every time. Called every 100 ms, two answers were fresh in the first second, then the same figures until the second ended. Called once a second, all 60 answers were fresh. This matches the rate limit in the open-source XNU kernel for processes that are not part of the system, which no header or Apple document describes. In that source the allowance is per process and shared with `host_statistics` for CPU load, so another part of the app calling either in the same second could get a cached answer. That sharing was read from the source, not measured. At one read a second this source stays inside the allowance.

To reproduce (about a minute; `SIGHT_MEASURE_SECONDS` changes the number of spaced reads):

```
SIGHT_MEASURE=memory swift test -c release -Xswiftc -enable-testing \
    --package-path Packages/SightVitals --filter MemoryCostTests
```

## 6. Left out, and why

| Left out | Why |
|---|---|
| The pressure level when the source starts | The only way found is the sysctl `kern.memorystatus_vm_pressure_level`, readable without privileges, which gives 1, 2 or 4 (normal, warning, critical, the same numbers as the dispatch flags). It is in no public header or Apple document, and whether undocumented interfaces may be used is not decided (spike S2 §7). With it, `memory.pressure` would be known from the first read instead of from the first change |
| `kern.memorystatus_level` | What `memory_pressure` prints as "System-wide memory free percentage". Undocumented, and not asked for |
| Top five consumers | VIT-2 asks for them, but per-process figures belong to the per-process sampler (M1-08) |
| Page-in, swap-in and compression rates | Not asked for by VIT-2. The counters are in the same structure if a later ticket wants them |
| Memory-tagging fields of `vm_statistics64` | Newer than the fields the source reads, and not asked for |

## 7. Tests

- **Fixtures** (`MemoryFormulasTests`, `MemoryPressureTests`, `MemorySourceTests`), on made-up figures for a 16 GB Mac: each formula; how the parts add up; a missing swap figure; no swap set up (a known zero); each pressure level, and pressure not yet reported; an event naming several levels; counts that would go below zero or overflow; a failed read (`readFailed`) and a source that cannot read at all (`interfaceMissing`). Every set of readings goes through `contradictions(in:)`.
- **This Mac** (`MemorySourceTests`): only what holds on any Mac. The source is available; every figure that is always counted is known and between zero and physical memory; app and free, when known, too; the share is between 0 and 1; swap used is not more than swap total; pressure, when known, is one of the three states; no contradictions.
- **Cost** (`MemoryCostTests`): runs only when asked for, as above.
