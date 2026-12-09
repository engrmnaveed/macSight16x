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
| `cpu.core.usage`, `.user`, `.system` | The same three shares for one core's time | `.index(n)`: the core's position from 0 in the kernel's list of processors | Every Mac |
| `cpu.level.usage`, `.user`, `.system` | The same three shares for the time of one kind of core | `.index(n)`: the performance level, 0 being the highest-performance kind | Only where the source can tell which core is of which kind: today, a Mac with one kind (§4) |
| `cpu.load.1m`, `cpu.load.5m`, `cpu.load.15m` | Threads running or waiting to run, averaged by the kernel over 1, 5 and 15 minutes. Not a whole number | None | Every Mac |

Usage is user plus system for every group. **Idle is not a metric**: it is 1 minus usage, which a screen that shows it works out. A share is `.unknown(.notReported)`:

- on the first read, and on any read whose context says something came between it and the previous read (`continuousElapsed` is `nil`);
- for every group when the number of cores the kernel lists changed between the two reads;
- for a core whose counters went backwards, or whose ticks over the interval stray from the median core's by more than 8 ticks plus 2% (§3), and for every group that holds it: the whole machine, its level;
- for a core whose counters did not move at all. It adds no time to its groups, so their figures stand.

Facts that do not change from one second to the next are on `CPUFacts`, read with `CPUSource.facts()` and, since M1-20, kept by the sampler, which screens read them from (`VitalsProvider.facts(_:)`):

| Fact | Interface |
|---|---|
| Physical and logical cores available in the current power mode | `hw.physicalcpu`, `hw.logicalcpu` |
| Each kind of core (a `CoreLevel`): its level, and its physical and logical cores | `hw.nperflevels`, `hw.perflevelN.physicalcpu`, `hw.perflevelN.logicalcpu`. `notCovered` where the system reports no levels |
| When the Mac last started | `kern.boottime` |

The kernel moves the boot time when the Mac's clock is set, and only a new read follows it. The sampler reads the facts again at the start of each run and after a late wakeup; a screen that shows the uptime after the clock may have been set asks first with `refreshFacts(of:)`.

**Size.** On this Mac the source gives 51 metrics: 3 for the whole machine, 3 for each of 15 cores, and 3 load averages. At one point a second for an hour that is about 4.3 MB of points, by the figure in architecture §6.4, and on a Mac with 32 cores about 8.6 MB.

**Load averages across sleep.** The kernel updates the load averages on a timer that does not run while the Mac sleeps, so they hold still across a sleep: the first reads after a wake give the averages from before it, and they move on from there. Not measured here (**Verify**, §10).

**Uptime is a fact, not a metric.** It grows by exactly a second every second, so an hour of it at one point a second would be 3,600 points that say nothing the boot time does not. A screen shows the time from `bootTime` to the moment it draws.

## 2. Interfaces

Every interface the source calls is documented:

| Interface | Documentation |
|---|---|
| `host_processor_info` with `PROCESSOR_CPU_LOAD_INFO`: per-core tick counters `cpu_ticks[CPU_STATE_MAX]` | `<mach/mach_host.h>`, `<mach/processor_info.h>`; the states `CPU_STATE_USER`, `SYSTEM`, `IDLE`, `NICE` in `<mach/machine.h>` |
| `getloadavg` | `getloadavg(3)` |
| `hw.nperflevels`, `hw.perflevelN.physicalcpu`, `hw.perflevelN.logicalcpu` | The comment above the `hw` names in `<sys/sysctl.h>`, and Apple's article [Determining system capabilities](https://developer.apple.com/documentation/kernel/1387446-sysctlbyname/determining_system_capabilities): "Lower values of N indicate higher-performance core types" |
| `hw.physicalcpu`, `hw.logicalcpu`, `kern.boottime` | `sysctl(3)`; `KERN_BOOTTIME` in `<sys/sysctl.h>` |
| `vm_deallocate`, to free the counters the kernel copied in | `<mach/vm_map.h>` |
| `mach_host_self`, the host port; `mach_task_self_`, this process's own task port | `<mach/mach_init.h>` |

The kernel copies the counters into the reading process's memory; the reader frees them at once with `vm_deallocate`, and takes the host port once, since each call of `mach_host_self()` adds a reference to it. Each call takes microseconds (§7), so a read stays on the shared cooperative pool.

`host_processor_info` is not cached the way `host_statistics` is for an ordinary process (see the memory source's notes): read every 10 ms, it gave a fresh answer 100 times out of 100, each 15 to 25 ticks further on across the 15 cores; every 100 ms, about 150; every second, about 1,500. Two reads microseconds apart can be the same, since a tick is 10 ms. The source does not call `host_statistics`, so it neither uses nor depends on that cache.

## 3. How the figures are made

- **Shares are differences of counters.** Each core has four tick counters: user, system, idle and nice. A core's share of a state is that state's ticks since the previous read divided by all its ticks since then. The whole machine's shares add up every core's ticks first, so they are the cores' shares weighted by each core's ticks, which over one interval are the same for every core to within a tick or two. A level's shares do the same over its cores, so the levels, weighted by their cores, add up to the whole machine.
- **Nice time is user time.** The kernel keeps a nice counter, but it stayed at zero on this Mac even while three busy loops ran under `nice -n 15`. It is counted as user time, so that usage still counts it if a kernel ever fills it, and there is no `cpu.nice` metric.
- **The counters are 32 bits wide and wrap.** A step is taken modulo 2³², so a counter that wrapped between two reads counts the ticks across the wrap. At 100 ticks a second a counter wraps after about 497 days of awake time, which an idle counter on a long-running Mac reaches. A forward step of 2³¹ ticks or more (about 248 days) cannot happen between two reads with nothing between them, which are at most an hour apart, so it is taken as a counter that went backwards: that core has no figure.
- **A core's idle counter steps back now and then, without a reset.** Read back to back for 20 seconds (6.0 million reads), some core's idle counter stepped back 27 times, by up to 103 ticks; no other counter did. A probe in the review saw 21 in 5.7 million reads, by up to 69. Read through the sampler, every second and every five seconds for 10 minutes in all, no counter stepped back. A step back the source sees gives that core no figure. The harder case is a read that lands while the counter is ahead, followed by one after it has caught up: the core then has too many idle ticks in one interval and too few in the next, and nothing steps back.
- **So a core whose ticks stray from the other cores' has no figure.** Every core counts the same time, so over one interval their ticks agree to within a few. A core whose ticks are more than 8 ticks plus 2% of the median away from the median core's has no figure, nor has any group that holds it: at one read a second that is 10 ticks, at one read every five seconds 18. The widest gaps measured were ±3 ticks at one second and −7 to +4 at five seconds (in the review's run under 34 threads), so the band is about three and 2.5 times as wide. It was widened from 1% after review: one stray core blanks the whole-machine figure, so a false alarm would make the menu bar figure flicker. A read ahead smaller than the band goes through, and can move one core's figures by up to 10 points for two intervals at one read a second. Cores that did not move are not checked, and with fewer than two cores that moved nothing is.

  The band was measured through the live sampler with `CPUTickBandTests`: two sources that record every core's ticks, one read every second and one every five seconds, idle for 4 minutes and under 8 and 20 busy loops for 4 and 2 minutes. Gaps are in ticks.

  | Read | Load | Core intervals | Off the interval × 100 | Off the median core | Steps back |
  |---|---|---|---|---|---|
  | Every second | None | 3,585 | −3.6 to +2.2 | −3 to +2 | 0 |
  | Every second | 8 busy loops | 3,600 | −3.5 to +2.9 | −3 to +3 | 0 |
  | Every second | 20 busy loops | 1,785 | −1.7 to +2.2 | −2 to +2 | 0 |
  | Every 5 s | None | 705 | −8.3 to +1.5 | −6 to +2 | 0 |
  | Every 5 s | 8 busy loops | 720 | −7.5 to +2.6 | −5 to +3 | 0 |
  | Every 5 s | 20 busy loops | 345 | −1.6 to +1.8 | −2 to +2 | 0 |
  | Every second | 24 busy loops, 12 min | 10,485 | −2.3 to +2.5 | −2 to +2 | 0 |
  | Every 5 s | 24 busy loops, 12 min | 2,085 | −2.1 to +2.2 | −2 to +2 | 0 |
  | Every second | None, 12 min | 10,485 | −2.9 to +2.6 | −3 to +3 | 0 |
  | Every 5 s | None, 12 min | 2,085 | −6.3 to +2.0 | −6 to +3 (5 gaps of 4 or more, 1 of 6, none of 8) | 0 |

  With the guard in place, a further 2 minutes idle (1,785 core intervals at one second, 345 at five) left no core outside the band.

  The interval's length times the tick rate held a band about as narrow, but the other cores are the reference. A sleep shorter than the interval that ends before the next read gives a read the sampler counts as continuous (no slot was missed), whose length on the sampler's clock includes the sleep while no core's ticks do. Against the interval's length every core would then fall outside the band; against each other, none does. That case was reasoned from the sampler's code, not measured: the Mac was not put to sleep (§10).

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
- Each core's counters together, divided by 100, came to 99.75% to 99.95% of the awake time since the Mac started (`mach_absolute_time`, converted with `mach_timebase_info`), and to about 83% of the time including sleep (`mach_continuous_time`): the counters track awake time, within 0.25%.
- `kern.clockrate` reports `hz` and `stathz` of 100, and `sysconf(_SC_CLK_TCK)` 100. The Mach timebase on this Mac is 125/3 ns per unit (24 MHz), so a Mach unit would move 24 million times a second.

`<mach/processor_info.h>` also declares `PROCESSOR_CPU_COUNTERS_INFO`, with 64-bit user, system and idle times in Mach time units. On this Mac it returned `KERN_NO_ACCESS` (8) to an ordinary process, so it is not used.

## 6. Compared with the system

`top -l 2 -n 0 -s 10` and `iostat -n 0 -c 2 -w 10` each print a line as they take each of two samples, and the second line covers the 10 seconds between them. `CPUComparisonTests` runs each tool alone and reads the source as each of those lines arrives, so both figures cover the same interval. Following the tool matters: `top` takes about 1.2 seconds to take its first sample, and a first attempt that read on the clock for 5 seconds instead found differences of 3 to 7 points while other work came and went, `top` and `iostat` disagreeing with each other by 7.

"No load" is no load started for the test; other sessions were working on the Mac. The loads were busy loops started before the test and ended by themselves after 32 seconds. Percentages of all cores' time; `iostat` gives whole percents, and Sight's idle is 100 minus its usage.

| Load | Tool | Tool: user / system / idle | Sight: user / system / idle | Usage, tool | Usage, Sight |
|---|---|---|---|---|---|
| None | `top` | 2.39 / 2.40 / 95.55 | 2.40 / 2.03 / 95.57 | 4.79 | 4.43 |
| None | `iostat` | 11 / 3 / 86 | 10.70 / 3.33 / 85.97 | 14 | 14.03 |
| 8 busy loops | `top` | 72.21 / 8.10 / 19.76 | 72.18 / 8.00 / 19.82 | 80.31 | 80.18 |
| 8 busy loops | `iostat` | 65 / 6 / 29 | 64.79 / 6.41 / 28.80 | 71 | 71.20 |
| 20 busy loops | `top` | 93.97 / 6.20 / 0.00 | 94.00 / 6.00 / 0.00 | 100.17 | 100.00 |
| 20 busy loops | `iostat` | 94 / 6 / 0 | 93.98 / 6.02 / 0.00 | 100 | 100.00 |

Every figure agrees within half a point (`iostat` rounds to whole percents), well inside the 3 points the ticket allows. `top`'s three figures add up to a little over 100.

Neither tool reports usage per core; Activity Monitor's CPU History draws it but gives no figures, and `powermetrics` needs administrator rights. Per core, the checks are that each core's usage is its user plus system time and stays between 0 and 1, that the cores add up to the whole machine (in the tests), and that the load shows on the cores it should: with 8 loops, cores 10 to 14 read 100% and the others 46 to 76%; with 20 loops, every core read 100%; and the experiment in §4 put background work on cores 5 to 9 only.

The per-level figures cannot be compared on this Mac, which has two levels (§4). Their arithmetic is tested with fixtures: two levels of three and two cores, weighted by their cores, add up to the whole machine to within 10⁻¹².

## 7. Cost

Measured with `CPUSourceMeasurementTests` in a release build, three times, the last with the guard of §3; the ranges cover all three. CPU time is the test process's own user and system time from `proc_pid_rusage`, converted from Mach time units. Other work ran on the Mac.

| What | CPU per read | Wall per read | Share of one core at one read a second |
|---|---|---|---|
| The system calls alone (`host_processor_info` and `getloadavg`), 20,000 reads in a row | 3.2–3.5 µs | 3.2–3.5 µs | 0.0003–0.0004% |
| A whole read, `sample(context:)`: the calls, the guard, the shares and the readings for 15 cores, 20,000 reads in a row | 7.7–8.9 µs | 7.7–8.9 µs | 0.0008–0.0009% |

A read does not block: wall time equals CPU time. As a check in place, the sampler reading this source alone every second for 60 seconds used 0.042–0.043% of a core (the test process idle: 0.0004–0.0008%). That is what architecture §6.5 measured for the sampler alone with seven sources that do nothing, 0.031–0.047%. A read adds under 9 µs to a wakeup; the wakeup itself is most of the cost.

To reproduce the cost (about three minutes), the comparison (§6, under a minute) and the band (§3, about four and a half minutes by default); `SIGHT_MEASURE_SECONDS` changes the length of each:

```
SIGHT_MEASURE=cpu swift test -c release -Xswiftc -enable-testing \
    --package-path Packages/SightVitals --filter CPUSourceMeasurementTests
SIGHT_MEASURE=cpu-compare swift test -c release -Xswiftc -enable-testing \
    --package-path Packages/SightVitals --filter CPUComparisonTests
SIGHT_MEASURE=cpu-band swift test -c release -Xswiftc -enable-testing \
    --package-path Packages/SightVitals --filter CPUTickBandTests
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

## 10. Verify

- **On the test Mac.** The ticket's "Done when" names the test Mac; the comparison (§6), the cost (§7) and the band (§3) were measured on the development Mac. Repeat `CPUComparisonTests` and `CPUTickBandTests` on the test Mac and add the figures here.
- **Load averages across sleep** (§1): read them just before and just after a sleep.
- **A sleep inside an interval** (§3): read every five seconds, sleep the Mac for about two seconds between reads, and check that the read after the wake keeps every core's figure.
- **A virtual Mac** (§3): while the host does not run one of its virtual CPUs, that CPU's user and system counters may fall behind the others' and catch up later, which would put it outside the band and leave the whole machine without a figure for that read. Reasoned, not measured: run `CPUTickBandTests` on a virtual Mac, such as the one CI uses, and count the cores outside the band.
- **Ticks that fall short of the wall clock.** Summed over every core, the ticks fell short of the wall clock by up to about 0.017 of a core per core under load, and never ran ahead ([processes.md](processes.md) §4.3). Usage here is busy ticks over all ticks, so it is skewed only if the missing ticks were busy time, and then by at most about 1.7 points per core. `top` reads the same ticks, so a comparison with it cannot show this; it needs a source of busy time that does not come from the ticks.
