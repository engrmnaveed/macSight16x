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

The machine's physical memory is a fact, not a metric: `MemorySource.facts()` returns a `MemoryFacts` with `physicalMemory` in bytes, read on request. Activity Monitor's "GB" are binary (1 GB is 1,073,741,824 bytes), as `SightFormatter.memorySize(_:)` counts them. The sampler keeps it (`VitalsProvider.facts(MemoryFacts.self)`, M1-20); it does not change while the Mac runs, so the source never says it changed.

## 2. Where each figure comes from

Every call is declared in a public header of the macOS SDK. Nothing undocumented is used.

| Call | Header | Gives |
|---|---|---|
| `mach_host_self` | `mach/mach_init.h` | The host port the two calls below take. Taken once for the process |
| `host_statistics64(host, HOST_VM_INFO64, …)` | `mach/mach_host.h`; the structure `vm_statistics64` in `mach/vm_statistics.h` | Page counts: `free_count`, `speculative_count`, `wire_count`, `internal_page_count`, `external_page_count`, `purgeable_count`, `compressor_page_count` |
| `host_page_size` | `mach/mach_init.h` | The size of the pages those counts are in (16,384 bytes here). Read once |
| `sysctl` with `CTL_HW`, `HW_MEMSIZE` (`hw.memsize`) | `sys/sysctl.h`; `sysctl(3)` | Physical memory in bytes. Read once |
| `sysctl` with `CTL_VM`, `VM_SWAPUSAGE` (`vm.swapusage`) | `sys/sysctl.h`, `struct xsw_usage` | Swap total and used, in bytes |
| `DispatchSource.makeMemoryPressureSource` | `dispatch/source.h`, `DISPATCH_SOURCE_TYPE_MEMORYPRESSURE` | Changes of the pressure level |

The fields the source reads were all in revision 1 of `vm_statistics64`. The reader asks for the whole structure the SDK declares. If the kernel fills fewer words than reach `internal_page_count`, the interface is missing and the source reports itself unavailable; any other failed call is one failed read, and the source stays available. The page size and physical memory do not change while the Mac runs, so the reader reads them on the first read and keeps them.

## 3. Formulas

With `p` the page size and `P` physical memory in bytes:

| Metric | Formula |
|---|---|
| used | `P − (free_count − speculative_count + external_page_count) × p` |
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
- **Used, free and cached** together are physical memory plus purgeable pages: purgeable pages are in both used and cached, as Activity Monitor counts them (its "Memory Used" and "Cached Files", with the free pages, add up to more than its "Physical Memory" by about the purgeable amount). Speculative pages are in cached only.
- **Used is not app, wired and compressed together.** `used − (app + wired + compressed)` is the physical memory in none of the page lists the structure counts, plus purgeable pages. Both were positive on this Mac, but no header promises that the page lists never add up to more than physical memory, so **a screen must not assume the difference is zero or more**. The rest of this section is about that difference.

Speculative pages are counted twice in the structure: `mach/vm_statistics.h` says they are inside `free_count`, and on this Mac `internal_page_count + external_page_count` equalled the active, inactive and speculative pages together in every read, so they are inside `external_page_count` too. Used takes them out once, through free pages (§3.1).

### 3.1 Which "used"

The ticket gave "memory used is app memory plus wired plus compressed", and said to follow Activity Monitor where definitions differ. On this Mac they differ. Activity Monitor's "Memory Used" was 2.1 to 2.4% of physical memory above the sum of its own App Memory, Wired Memory and Compressed figures, in all three samples (§4). The formula in §3 matched it to the hundredth of a point in sample B, the sample with its speculative count recorded (the earlier formula below: within 0.04 points in samples A and B); app plus wired plus compressed would have read 2.2 to 2.6 points low, outside the ticket's 2% tolerance. So `memory.used` follows Activity Monitor.

An earlier version of the formula, `P − (free_count + external_page_count) × p`, took speculative pages out twice. The two versions differ by exactly the share of speculative pages, and that share varies a lot: 0.02 to 0.20% of physical memory in the reads behind §4, about 1% after reading large files ahead, and about 2% in other live reads on the same day. So the two formulas can differ by about two points, as much as the ticket's whole tolerance. The formula takes them out once because the structure counts them twice (above), and sample B fits that: the earlier formula read 0.02 points low there, with speculative pages at 0.02%. It is **not yet settled against Activity Monitor**: a sample with many speculative pages (read ahead from large files with `F_RDADVISE`, without being used, about 1% of physical memory) was prepared, but the Mac's screen was locked and Activity Monitor could not be read (§7).

What the difference is made of, on this Mac:

| Part | Share of physical memory | Note |
|---|---|---|
| Pages in none of the counted lists | 1.87% | The same in every read: physical memory less free, active, inactive, wired and compressor pages |
| Purgeable pages | 0.31 to 0.60% | Counted in used, and again in cached |

What the uncounted pages hold is not documented. This Mac reports memory-tagging storage in the newer fields of the structure (3.1% of physical memory set aside for it, of which 0.4% held tags); that accounts for part of it at most. Whether Activity Monitor on earlier macOS versions showed "Memory Used" equal to the three parts was not checked here.

For screens: the A7b memory dropdown draws app, wired and compressed, with "the rest available". Used is not those three parts together, so a screen that shows both has to show or word the difference, and must not assume it is zero or more. How A7b does it is decided in that screen's ticket.

### 3.2 Free

Activity Monitor does not show free memory, so free follows `vm_stat`, whose "Pages free" is `free_count − speculative_count`. `mach/vm_statistics.h` says speculative pages are already counted in `free_count`: they hold data read ahead from disk that nobody has used yet. Counting them as free as well would have read 0.02 to 0.20% of physical memory higher here, and counted them in both free and cached.

### 3.3 Pressure

The documented route is the dispatch memory-pressure source. It reports **changes** only: the header says the condition "has returned to normal", "has changed to warning", "has changed to critical". No public header or Apple document gives the level at the moment the source starts, so `memory.pressure` is `.unknown(.notReported)` until the level first changes after the source is made. On a Mac that stays at normal, that can be for as long as the app runs (§6, §7).

**No coverage word of its own** (settled with M1-20). `memory.pressure` stays `exact` with a reading that is unknown until the first change: a new `Coverage` word for "exact only after its first change" would add to the vocabulary every provider and screen shares (`../architecture.md` §16.4) for one metric that already tells the truth without it. Reopen this only if a second metric needs the same word; if the level becomes readable at any moment (§6), the question goes away.

- The watcher lives as long as the `MemorySource`, and its deinit cancels the dispatch source. Its handler runs on a shared utility queue, stores the level under a lock, and asks the sampler for a read at the next whole second (`readSoon()`, M1-20): a change of pressure reaches subscribers within a second even when nobody watches memory, and a storm of changes is read at most once a second. A read takes the latest level.
- A source joins every event since its handler last ran into one mask. A mask with more than one level means the level changed more than once and the order is lost: the level is unknown until the next event. Never the worse of the two, never the last bit.

## 4. Compared with the system

Paired samples, taken while the Mac was busy with other work. Each pair is Activity Monitor's Memory tab, read from a screenshot, and the formulas of §3 run on fresh counters within the same second. Activity Monitor updates on its own schedule, so its figures can be a few seconds older. Figures are shares of physical memory, so the Mac's memory size is left out, as in spike S2.

| Figure | Activity Monitor (A) | Source (A) | Difference | Activity Monitor (B) | Source (B) | Difference |
|---|---|---|---|---|---|---|
| Memory Used | 85.10% | — | — | 85.19% | 85.19% | 0.00 |
| App Memory | 41.83% | 41.90% | +0.07 | 42.48% | 42.38% | −0.10 |
| Wired Memory | 13.04% | 12.87% | −0.17 | 12.88% | 12.89% | +0.01 |
| Compressed | 27.94% | 27.93% | −0.01 | 27.75% | 27.75% | 0.00 |
| Cached Files | 14.81% | 14.92% | +0.11 | 14.58% | 14.67% | +0.09 |
| Swap Used | 11.60% | 11.61% | +0.01 | 11.60% | 11.61% | +0.01 |
| *Speculative pages* | | *not recorded* | | | *0.02%* | |
| *Used, earlier formula (§3.1)* | | *85.06%* | *−0.04* | | *85.17%* | *−0.02* |
| *App + wired + compressed* | | *82.70%* | *−2.40* | | *83.02%* | *−2.17* |

The speculative count was not recorded for sample A, so its used under the formula of §3 is not known; the earlier formula read 0.04 points low there. The largest difference in the four figures the ticket names is 0.17 points (wired, sample A), against a tolerance of 2. Cached files read about 0.1 points above Activity Monitor in samples A and B; the cause was not found, and it is inside the tolerance. A first pair, taken before any of these, agreed on app, wired, compressed and cached within 0.25 points; there app plus wired plus compressed was 2.63 points below Activity Monitor's "Memory Used".

The other tools, run in the same second as the source:

- **`vm_stat`**: its "Pages free" was 37,983 against `free_count − speculative_count` = 37,986 a moment earlier. Its "Pages wired down", "File-backed pages", "Anonymous pages" and "Pages occupied by compressor" are the same counters as `wire_count`, `external_page_count`, `internal_page_count` and `compressor_page_count`, and agreed to within the change between two calls.
- **`sysctl vm.swapusage`**: the same structure the source reads; used and total equal to the byte. Activity Monitor's "Swap Used" matched it to its two decimals.
- **`memory_pressure`**, run without `sudo`: prints page counts and "System-wide memory free percentage" (58 to 60% here), not the pressure level. Activity Monitor's graph was green throughout. The source reported pressure as unknown, as designed, because the level did not change during the samples.

## 5. Cost

The first read takes the page size and physical memory (`host_page_size`, one `sysctl`) and keeps them. Every read makes two system calls (`host_statistics64` and one `sysctl` for swap) and applies the formulas. Measured with the release build (`MemoryCostTests`): 60 reads one second apart, as the sampler reads a watched source, each timed on the wall clock (`ContinuousClock`) and in the calling thread's CPU time (`clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)`).

| Call | Calls | Mean wall time | Median | 99th percentile | Mean CPU time |
|---|---|---|---|---|---|
| Reader, one call a second | 60 | 20.2 µs | 20.5 µs | 31.6 µs | 23.5 µs |
| Reader, back to back (mostly the kernel's cached answer) | 20,000 | 0.87 µs | 0.88 µs | 1.08 µs | 1.01 µs |
| Formulas alone | 20,000 | 0.33 µs | 0.33 µs | 0.42 µs | 0.47 µs |
| `facts()` | 20,000 | 0.04 µs | 0.04 µs | 0.04 µs | 0.17 µs |

That is 0.0024% of one core at one read a second and 0.0005% at one every five seconds. An earlier run the same day, with the page size and physical memory read every time, measured a median of 13 µs for the spaced reads; the spread between runs is larger than what the two saved calls cost. Nothing in a read blocks, so it runs where it is called, on the cooperative pool.

### 5.1 The kernel's cache

The kernel keeps one cached answer to `host_statistics64(HOST_VM_INFO64)` **for all processes**, and hands it out when the call is made often, by this process or by any other. No header or Apple document describes this; it was measured here with two ordinary processes:

| This process reads | Another process meanwhile | Reads that differed from the read before | Age of the answers |
|---|---|---|---|
| every 300 ms | nothing | 25 of 25 | — |
| every 300 ms | calls the same function 200 times a second | 8 of 25 | median 0.44 s, up to 0.92 s |
| every 300 ms | calls `host_statistics(HOST_CPU_LOAD_INFO)` 200 times a second | 24 of 25 | — |
| every second | nothing | 30 of 30 | — |
| every second | calls the same function 200 times a second | 30 of 30 | median 27 ms, up to 95 ms; 21 of 30 were answers the other process had already been given |

The age of an answer is the time since the other process first received it. While the other process polled, a new answer appeared 4.5 to 5.6 times a second, with gaps of up to 1.0 s. Back to back, 20 calls from one process returned the same figures every time.

So **another program polling this call can make the memory figures up to about a second old**, even at the sampler's one read a second; fresh answers are not guaranteed. A cached answer is still one consistent set of counts from one moment, so the figures stay consistent with each other. Calls for CPU load did not affect it.

To repeat the cache measurement, save this as `cache-probe.swift`:

```swift
import Darwin

let host = mach_host_self()

/// Three counts that change whenever anything on the Mac faults in a page.
func vmAnswer() -> [UInt64] {
    var stats = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
    _ = withUnsafeMutablePointer(to: &stats) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            host_statistics64(host, HOST_VM_INFO64, $0, &count)
        }
    }
    return [stats.faults, stats.zero_fill_count, UInt64(stats.free_count)]
}

func cpuLoad() {
    var info = host_cpu_load_info()
    var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
        }
    }
}

switch CommandLine.arguments.dropFirst().first {
case "poll-vm", "poll-cpu": // 200 calls a second for 15 seconds
    let memory = CommandLine.arguments[1] == "poll-vm"
    for _ in 0 ..< 3000 {
        if memory { _ = vmAnswer() } else { cpuLoad() }
        usleep(5000)
    }
case "read": // a read every 300 ms, 25 times
    var previous = vmAnswer()
    var differed = 0
    for _ in 0 ..< 25 {
        usleep(300_000)
        // Fault in fresh memory, so this process alone changes the counts between two reads.
        let memory = UnsafeMutableRawPointer.allocate(byteCount: 1 << 20, alignment: 16384)
        memset(memory, 1, 1 << 20)
        memory.deallocate()
        let answer = vmAnswer()
        differed += answer == previous ? 0 : 1
        previous = answer
    }
    print("\(differed) of 25 reads differed from the read before")
default:
    print("usage: cache-probe poll-vm | poll-cpu | read")
}
```

Then build it and run the three cases; each takes about 15 seconds:

```
swiftc -O cache-probe.swift -o cache-probe
./cache-probe read                            # alone: most reads differ
./cache-probe poll-vm & ./cache-probe read; wait   # another process polls the memory call: about 8 of 25
./cache-probe poll-cpu & ./cache-probe read; wait  # another process polls CPU load: most reads differ
```

Two rounds of this on 4 December 2026 gave 19 and 24 of 25 alone, 9 and 8 with the memory call polled, and 21 and 20 with CPU load polled. Any other program polling the memory call at the same time lowers the first and third figures.

To reproduce the cost (about a minute; `SIGHT_MEASURE_SECONDS` changes the number of spaced reads):

```
SIGHT_MEASURE=memory swift test -c release -Xswiftc -enable-testing \
    --package-path Packages/SightVitals --filter MemoryCostTests
```

## 6. Needs a decision

| What | Gives | Why it is not used |
|---|---|---|
| The sysctl `kern.memorystatus_vm_pressure_level` | The pressure level at any moment, readable without privileges: 1, 2 or 4 (normal, warning, critical, the same numbers as the dispatch flags). With it, `memory.pressure` would be known from the first read instead of from the first change | It is in no public header or Apple document, and whether undocumented interfaces may be used is not decided (spike S2 §7) |

## 7. Verify

- **A watcher started while the level is already warning or critical.** Whether the dispatch source then delivers an event at once, or only at the next change, was not tested: the level stayed normal here, and raising it on purpose needs a memory-hungry test on the test Mac. If no event comes, `memory.pressure` stays unknown through the whole of a high-pressure spell that began before the app started.
- **Speculative pages inside `external_page_count`.** Seen in every read on this Mac (§3); no header says so. The formula for used depends on it.
- **Used with many speculative pages, against Activity Monitor.** This one reading decides between the two formulas of §3.1: whether Activity Monitor takes speculative pages out of "Memory Used" once, as the formula does, or twice. It needs a person at the screen, because Activity Monitor cannot be read while the screen is locked. To take it: read large files that are not in memory ahead with `fcntl(F_RDADVISE)` until `vm_stat` shows speculative pages near 1% of physical memory, then read Activity Monitor and the source within the same second. Not taken because the screen was locked.

## 8. Left out, and why

| Left out | Why |
|---|---|
| `kern.memorystatus_level` | What `memory_pressure` prints as "System-wide memory free percentage". Undocumented, and not asked for |
| Top five consumers | VIT-2 asks for them, but per-process figures belong to the per-process sampler (M1-08) |
| Page-in, swap-in and compression rates | Not asked for by VIT-2. The counters are in the same structure if a later ticket wants them |
| Memory-tagging fields of `vm_statistics64` | Newer than the fields the source reads, and not asked for |

## 9. Tests

- **Fixtures** (`MemoryFormulasTests`, `MemoryPressureTests`, `MemorySourceTests`), on made-up figures for a 16 GB Mac: each formula; how the parts add up; speculative pages leaving used once; a missing swap figure; no swap set up (a known zero); each pressure level, and pressure not yet reported; an event naming several levels; counts that would go below zero or overflow; a kernel without the fields (`interfaceMissing`) and any other failed call (`readFailed`, source still available); physical memory through the injected reader. Every set of readings goes through `contradictions(in:)`.
- **Field mapping** (`MemoryReaderTests`): a `vm_statistics64` with a different number in every word, so each count is shown to come from its own field.
- **This Mac** (`MemorySourceTests`): only what holds on any Mac. The source is available; every figure that is always counted is known and between zero and physical memory; app and free, when known, too; the share is between 0 and 1; swap used is not more than swap total; pressure, when known, is one of the three states; no contradictions; the reader keeps the constants it read.
- **Cost** (`MemoryCostTests`): runs only when asked for, as above.
