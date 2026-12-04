# CPU source

Ticket M1-02, requirement VIT-1. The code is in [`Packages/SightVitals/Sources/SightVitals/CPU`](../../../Packages/SightVitals/Sources/SightVitals/CPU), its tests in [`Packages/SightVitals/Tests/SightVitalsTests/CPU`](../../../Packages/SightVitals/Tests/SightVitalsTests/CPU). The framework it plugs into is in [architecture §6.1 to §6.5](../architecture.md#6-vitals).

Measured on 4 December 2026 on one Mac: a MacBook Pro with an Apple M5 Pro (15 cores of two kinds), macOS 27.2.1, on mains power, while other work, including builds, ran on it. Figures from one machine on one day are sizes, not constants.

## 1. Metrics

The source is `CPUSource`, identifier `cpu`. Every metric it gives is `exact`: the kernel reports it. A share is a fraction from 0 to 1 of the time since the source's previous read.

| Name | Unit | Instance | Coverage |
|---|---|---|---|
| `cpu.usage` | Share of all cores' time spent running code (user plus system) | None | Every Mac |
| `cpu.user` | Share of all cores' time in user mode, nice time included | None | Every Mac |
| `cpu.system` | Share of all cores' time in the kernel | None | Every Mac |
| `cpu.idle` | Share of all cores' time idle | None | Every Mac |
| `cpu.core.usage`, `.user`, `.system`, `.idle` | The same four shares for one core's time | `.index(n)`: the core's position from 0 in the kernel's list of processors | Every Mac |
| `cpu.level.usage`, `.user`, `.system`, `.idle` | The same four shares for the time of one kind of core | `.index(n)`: the performance level, 0 being the highest-performance kind | Only where the source can tell which core is of which kind: today, a Mac with one kind (§4) |
| `cpu.load.1m`, `cpu.load.5m`, `cpu.load.15m` | Threads running or waiting to run, averaged by the kernel over 1, 5 and 15 minutes. Not a whole number | None | Every Mac |

User, system and idle add up to 1 for every group, and usage is user plus system. A share is `.unknown(.notReported)`:

- on the first read, and on any read whose context says something came between it and the previous read (`continuousElapsed` is `nil`);
- for every group when the number of cores the kernel lists changed between the two reads;
- for a core whose counters went backwards, and for every group that holds it: the whole machine, its level;
- for a core whose counters did not move at all. It adds no time to its groups, so their figures stand.

Facts that do not change from one second to the next are on `CPUFacts`, read on request with `CPUSource.facts()`:

| Fact | Interface |
|---|---|
| Physical and logical cores available in the current power mode | `hw.physicalcpu`, `hw.logicalcpu` |
| Each kind of core (a `CoreLevel`): its level, and its physical and logical cores | `hw.nperflevels`, `hw.perflevelN.physicalcpu`, `hw.perflevelN.logicalcpu`. `notCovered` where the system reports no levels |
| When the Mac last started | `kern.boottime` |

**Size.** On this Mac the source gives 67 metrics: 4 for the whole machine, 4 for each of 15 cores, and 3 load averages. At one point a second for an hour that is about 5.6 MB of points, by the figure in architecture §6.4, and on a Mac with 32 cores about 11 MB. A core's idle share is always 1 minus its usage, so leaving `cpu.core.idle` out would save a quarter of the per-core rings, at the cost of a screen working it out.

**Uptime is a fact, not a metric.** It grows by exactly a second every second, so an hour of it at one point a second would be 3,600 points that say nothing the boot time does not. A screen shows the time from `bootTime` to the moment it draws.

## 2. Interfaces

Every interface the source calls is documented:

| Interface | Documentation |
|---|---|
| `host_processor_info` with `PROCESSOR_CPU_LOAD_INFO`: per-core tick counters `cpu_ticks[CPU_STATE_MAX]` | `<mach/mach_host.h>`, `<mach/processor_info.h>`; the states `CPU_STATE_USER`, `SYSTEM`, `IDLE`, `NICE` in `<mach/machine.h>` |
| `getloadavg` | `getloadavg(3)` |
| `hw.nperflevels`, `hw.perflevelN.physicalcpu`, `hw.perflevelN.logicalcpu` | The comment above the `hw` names in `<sys/sysctl.h>`, and Apple's article [Determining system capabilities](https://developer.apple.com/documentation/kernel/1387446-sysctlbyname/determining_system_capabilities): "Lower values of N indicate higher-performance core types" |
| `hw.physicalcpu`, `hw.logicalcpu`, `kern.boottime` | `sysctl(3)`; `KERN_BOOTTIME` in `<sys/sysctl.h>` |

The kernel copies the counters into the reading process's memory; the reader frees them at once with `vm_deallocate`, and takes the host port once, since each call of `mach_host_self()` adds a reference to it. Each call takes microseconds (§7), so a read stays on the shared cooperative pool.

`host_processor_info` is not cached the way `host_statistics` is for an ordinary process (see the memory source's notes): read every 10 ms, it gave a fresh answer 100 times out of 100, each 15 to 25 ticks further on across the 15 cores; every 100 ms, about 150; every second, about 1,500. Two reads microseconds apart can be the same, since a tick is 10 ms. The source does not call `host_statistics`, so it neither uses nor depends on that budget.

## 3. How the figures are made

- **Shares are differences of counters.** Each core has four tick counters: user, system, idle and nice. A core's share of a state is that state's ticks since the previous read divided by all its ticks since then. The whole machine's shares add up every core's ticks first, so they are the cores' shares weighted by each core's ticks, which over one interval are the same for every core to within a tick or two. A level's shares do the same over its cores, so the levels, weighted by their cores, add up to the whole machine.
- **Nice time is user time.** The kernel keeps a nice counter, but it stayed at zero on this Mac even while three busy loops ran under `nice -n 15`. It is counted as user time, so that user, system and idle still add up to 1 if a kernel ever fills it, and there is no `cpu.nice` metric.
- **The counters are 32 bits wide and wrap.** A step is taken modulo 2³², so a counter that wrapped between two reads counts the ticks across the wrap. At 100 ticks a second a counter wraps after about 497 days of awake time, which an idle counter on a long-running Mac reaches. A step of 2³¹ ticks or more (about 248 days) cannot happen between two reads with nothing between them, which are at most an hour apart, so it is taken as a counter that went backwards: that core has no figure.

## 4. Which core is of which kind

The documented interfaces give how many cores there are of each kind, and that level 0 is the fastest. **No documented interface says which core, in the kernel's list, is of which kind.** `PROCESSOR_BASIC_INFO` gives the same type and subtype for every core, and nothing in `<sys/sysctl.h>`, `sysctl(3)` or Apple's documentation maps a processor number to a level.

So the source gives levels only where the answer needs no mapping: on a Mac with one kind of core, every core is in level 0, and there is one group, equal to the whole machine, and no empty second group. On a Mac with two or more kinds, such as this one, the `cpu.level.*` metrics are left out of the coverage. The code that groups cores by level takes a layout and is tested with a two-level one, so only the reader changes if a mapping is allowed later.

On this Mac, the guess one might make is wrong. Level 0 ("Super", 5 cores) and level 1 ("Performance", 10 cores) are laid out like this:

| Check | Cores 0 to 4 | Cores 5 to 9 | Cores 10 to 14 |
|---|---|---|---|
| Four busy loops at background quality of service (`taskpolicy -c background`), over 3 s | 0% | 87–91% | 0–9% |
| Five busy loops at the default quality of service, over 3 s | 0–3% | 5–17% | 99.7–100% |
| I/O Registry, `IODeviceTree` `cpus` entries, `cluster-type` by `logical-cpu-id` (undocumented property) | `M` | `M` | `P` |

The fastest kind is listed last, and the lower kind is split into two clusters of five, one of which stayed idle under the background load. A rule such as "level 0 comes first" or "the cores of each level are listed together, fastest first" would put the wrong cores in each group here. The level names and the chip's name come only from undocumented names (§8), so `CPUFacts` has neither.

## 5. The tick unit

**The host tick counters count ticks of 1/100 s, not Mach time units, and do not count time asleep.** M1-08 can rely on this for comparing per-process time with the host's; per-process times from `proc_pid_rusage` are in Mach time units (spike S2) and need `mach_timebase_info`.

How this was checked:

- Over intervals of 3 s, every core's four counters together moved 99.2 to 100.2 ticks a second, idle and under load.
- Each core's counters together, divided by 100, came to 831,105 to 832,745 s since the Mac started. The awake time (`mach_absolute_time`, converted with `mach_timebase_info`) was 833,170 s, and the time including sleep (`mach_continuous_time`) 1,007,161 s: the counters track awake time, within 0.25%.
- `kern.clockrate` reports `hz` and `stathz` of 100, and `sysconf(_SC_CLK_TCK)` 100. The Mach timebase on this Mac is 125/3 ns per unit (24 MHz), so a Mach unit would move 24 million times a second.

`<mach/processor_info.h>` also declares `PROCESSOR_CPU_COUNTERS_INFO`, with 64-bit user, system and idle times in Mach time units. On this Mac it returned `KERN_NO_ACCESS` (8) to an ordinary process, so it is not used.

## 6. Compared with the system

`top -l 2 -n 0 -s 10` and `iostat -n 0 -c 2 -w 10` each print a line as they take each of two samples, and the second line covers the 10 seconds between them. `CPUComparisonTests` runs each tool alone and reads the source as each of those lines arrives, so both figures cover the same interval. Following the tool matters: `top` takes about 1.2 seconds to take its first sample, and a first attempt that read on the clock for 5 seconds instead found differences of 3 to 7 points while other work came and went, `top` and `iostat` disagreeing with each other by 7.

"No load" is no load started for the test; other sessions were working on the Mac. The loads were busy loops started before the test and ended by themselves after 32 seconds. Percentages of all cores' time; `iostat` gives whole percents.

| Load | Tool | Tool: user / system / idle | Sight: user / system / idle | Usage, tool | Usage, Sight |
|---|---|---|---|---|---|
| None | `top` | 2.39 / 2.40 / 95.55 | 2.40 / 2.03 / 95.57 | 4.79 | 4.43 |
| None | `iostat` | 11 / 3 / 86 | 10.70 / 3.33 / 85.97 | 14 | 14.03 |
| 8 busy loops | `top` | 72.21 / 8.10 / 19.76 | 72.18 / 8.00 / 19.82 | 80.31 | 80.18 |
| 8 busy loops | `iostat` | 65 / 6 / 29 | 64.79 / 6.41 / 28.80 | 71 | 71.20 |
| 20 busy loops | `top` | 93.97 / 6.20 / 0.00 | 94.00 / 6.00 / 0.00 | 100.17 | 100.00 |
| 20 busy loops | `iostat` | 94 / 6 / 0 | 93.98 / 6.02 / 0.00 | 100 | 100.00 |

Every figure agrees within half a point (`iostat` rounds to whole percents), well inside the 3 points the ticket allows. `top`'s three figures add up to a little over 100.

Neither tool reports usage per core; Activity Monitor's CPU History draws it but gives no figures, and `powermetrics` needs administrator rights. Per core, the checks are that each core's shares add up to 1 and stay between 0 and 1, that the cores add up to the whole machine (in the tests), and that the load shows on the cores it should: with 8 loops, cores 10 to 14 read 100% and the others 46 to 76%; with 20 loops, every core read 100%; and the experiment in §4 put background work on cores 5 to 9 only.

The per-level figures cannot be compared on this Mac, which has two levels (§4). Their arithmetic is tested with fixtures: two levels of three and two cores, weighted by their cores, add up to the whole machine to within 10⁻¹².

## 7. Cost

Measured with `CPUSourceMeasurementTests` in a release build, twice; the ranges cover both runs. CPU time is the test process's own user and system time from `proc_pid_rusage`, converted from Mach time units. Other work ran on the Mac.

| What | CPU per read | Wall per read | Share of one core at one read a second |
|---|---|---|---|
| The system calls alone (`host_processor_info` and `getloadavg`), 20,000 reads in a row | 3.2–3.5 µs | 3.2–3.5 µs | 0.0003–0.0004% |
| A whole read, `sample(context:)`: the calls, the shares and the readings for 15 cores, 20,000 reads in a row | 8.0–8.9 µs | 8.0–8.9 µs | 0.0008–0.0009% |

A read does not block: wall time equals CPU time. As a check in place, the sampler reading this source alone every second for 60 seconds used 0.042–0.043% of a core (the test process idle: 0.0004–0.0006%). That is what architecture §6.5 measured for the sampler alone with seven sources that do nothing, 0.031–0.047%. A read adds about 9 µs to a wakeup; the wakeup itself is most of the cost.

To reproduce (about three minutes; `SIGHT_MEASURE_SECONDS` changes the sampler run):

```
SIGHT_MEASURE=cpu swift test -c release -Xswiftc -enable-testing \
    --package-path Packages/SightVitals --filter CPUSourceMeasurementTests
SIGHT_MEASURE=cpu-compare swift test -c release -Xswiftc -enable-testing \
    --package-path Packages/SightVitals --filter CPUComparisonTests
```

## 8. Left out, and why

| Left out | Why |
|---|---|
| `cpu.level.*` on a Mac with more than one kind of core | Which core is of which kind has no documented interface (§4). Needs a decision |
| The name of each kind of core ("Super", "Performance" here) | Only from `hw.perflevelN.name`, which exists but is in no header or Apple document. Needs a decision |
| The chip's name | Only from `machdep.cpu.brand_string`, which exists but is in no header or Apple document. `hw.model` is documented but names the Mac model, not the chip. Needs a decision |
| `cpu.nice` | The kernel reports zero; nice time is counted as user time (§3) |
| CPU frequency | `hw.cpufrequency` is deprecated in `<sys/sysctl.h>` and not present on Apple silicon |
| Top consumers | Per process, the job of the per-process sampler (M1-08), not a metric |
| Temperature | A sensor; M1-07 and spike S2 |

## 9. For the screens

- On a Mac with more than one kind of core, such as this one, there is no usage by kind until §8 is decided. A7a and B17 draw per-core bars "grouped performance and efficiency"; for now the bars can only be shown ungrouped, in the kernel's order.
- The kinds are not always "performance" and "efficiency". On this Mac the system names its two levels "Super" and "Performance", and none "Efficiency". The copy guide's sample "performance cores 31%, efficiency cores 9%" does not fit it. Without the undocumented names, the documented wording is by rank: level 0 is the fastest kind.
- Uptime is the time from `CPUFacts.bootTime` to now.
