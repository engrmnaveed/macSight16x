# Per-process sampler

Ticket M1-08, requirements VIT-1, VIT-2 and VIT-3 ("top five consumers") in [`PRD.md`](../../product/PRD.md). Code is in `Packages/SightVitals/Sources/SightVitals/Processes/`, tests in `Packages/SightVitals/Tests/SightVitalsTests/Processes/`.

Per-process figures are not metrics (`../../decisions.md` #28). The sampler is not a `MetricSource`, keeps no ring and no history, and publishes its own snapshot type on its own stream, keyed by `ProcessKey`. It follows the rules every vitals source follows ([README.md](README.md)) where they apply: rates from counters are unknown on the first read and after a hole, a counter that went backwards starts a new history and is never read as a wrap, and a missing figure is never a zero.

Measured on 4 December 2026 on one Mac: Apple M5 Pro, macOS 27.2.1, release build, other work running (several other programs, builds and tests). Figures from one machine on one day: treat them as sizes, not constants. **Verify** marks what was not tested here.

## 1. What it gives

`ProcessSampler` reads every process it may, on a schedule (§6), and after each pass publishes a `ProcessSnapshot` through `ProcessUsageProvider`: `latest()`, `updates()` (a new stream that starts with the newest snapshot) and `setWatched(_:)`. Screens and demo mode depend on the protocol, as they do on `VitalsProvider` for metrics. It keeps the newest snapshot when it stops, so when the person erases everything the wiring has it forget that one (`forget()`, [architecture.md](../architecture.md) §6.4).

| Field of `ProcessSnapshot` | Meaning |
|---|---|
| `time` | When the pass began |
| `scope` | Whose processes the reader could measure: `sameUser` (the person's own) or `allProcesses`. Always `sameUser` today (§2) |
| `coverage` | `read`, `notReadable` and `exited`, which add up to `listed`: every process in the system's list, counted once. `exited` is a listed process that had already ended: one that ended during the pass, or one its parent has not collected yet, which is counted again at every pass until it is |
| `processes` | A `ProcessUsage` for each process read, ordered by pid and start time |
| `groups` | The same processes grouped as apps, macOS services and lone processes (§3.5) |
| `unattributedCPU` | Busy CPU the processes read do not account for, in cores (§3.4) |
| `topProcesses(_:by:)`, `topGroups(_:by:)` | The first N by CPU, memory, disk or energy, and how many had no known figure (§3.6) |

| Figure of `ProcessUsage` | Unit | Meaning | From |
|---|---|---|---|
| `cpu` | cores (CPU seconds per second) | User and system time; 1 is one core kept busy | `ri_user_time + ri_system_time` of `proc_pid_rusage` (`RUSAGE_INFO_V6`), in Mach time units (§3.2) |
| `memory` | bytes | Physical memory footprint now | `ri_phys_footprint`: what `top` shows as MEM (§4.2) |
| `diskRead` | bytes per second | Read from storage for the process; reads the file cache answered are not counted | `ri_diskio_bytesread` (§3.3) |
| `diskWrite` | bytes per second | Written to files, counted when written, before the system sends them to the drive | `ri_diskio_byteswritten` (§3.3) |
| `energy` | watts | The CPU's energy for the process, as the kernel estimates it | `ri_energy_nj` (§3.3) |

Each record also has the process's `key` (pid and start time, `SightCore.ProcessKey`), its `name` (the kernel's, up to 32 bytes), its executable `path`, and its `app` bundle. Name and path are `ObservedString`: untrusted, printed as a placeholder, never built into anything (hard rule 4). No argument list or environment is ever read (hard rule 5).

Memory is a level and is known from the first pass. The other four are rates over the interval since the previous pass. They are unknown after a hole, when the counter went backwards, and on a process's first pass unless it started after the previous pass (§3.4).

## 2. Platform fact: whose processes an ordinary process can measure

Sight runs as an ordinary process with no entitlement and no root. One pass over 942 processes on a quiet Mac (no load of the test's own; other programs open):

| Call | The person's own (670) | root (164) | Other system accounts (108) |
|---|---|---|---|
| `proc_pid_rusage`: CPU, memory, disk, energy | all | refused, `EPERM` | refused, `EPERM` |
| `proc_pidinfo`, `PROC_PIDTASKINFO` | all | refused, `EPERM` | refused, `EPERM` |
| `proc_pidinfo`, `PROC_PIDTBSDINFO` (has the start time) | all | refused, `EPERM` | refused, `EPERM` |
| `proc_pidinfo`, `PROC_PIDT_SHORTBSDINFO` (owner, parent, name) | all | all | all |
| `proc_pidpath` | all | all | all |

This is the boundary spike S7 found for sockets (`../spikes/S7-no-entitlement.md` §4.1, §4.9), applied to resource use. `top` and `ps` are installed setuid root, so they see every process, and Activity Monitor shows them too. No documented interface gives an ordinary process the CPU, memory, disk or energy of another account's process.

**What it leaves unseen**, on a quiet Mac, from `top` (which sees everything) summed by owner over six 5-second samples:

- **CPU:** 47% to 53% of the CPU in use was in root's and the system accounts' processes, about 0.4 of a core.
- **Memory:** about 11% of the summed physical footprint.
- **The top five:** by CPU, three of the top five were processes Sight may not read: `fseventsd` and `kernel_task` (root) and `WindowServer` (a system account). By memory, `WindowServer` was third.

So a top five made by Sight cannot match Activity Monitor's All Processes view, and is never presented as if it did (hard rule 12). The lists are the person's own processes, which is what Activity Monitor shows under View > My Processes, and every snapshot says so in `scope` and `coverage`. Processes that cannot be read are counted, not named, and never shown with zeros. The CPU they use is not lost: it is in `unattributedCPU` (§3.4). Memory, disk and energy have no such line (§7).

The reader sits behind a seam (`ProcessUsageReader`, internal for now) so that the root helper planned for M4 can supply every process later, with `scope` set to `allProcesses`. **Verify** this table on each macOS release.

## 3. How the figures are made

### 3.1 One pass

1. The machine's CPU ticks, every core (`host_processor_info`, the same call and the same `TickDelta` arithmetic as the `cpu` source), and the time on two clocks: `mach_absolute_time`, the clock a process's start time is on, and `CLOCK_MONOTONIC`, which counts time asleep. Rates divide each change by the difference between two passes' times, taken here in the pass, so a pass that runs late under load does not skew them. Whether anything came between two passes is still the sampler's to say (§6).
2. Two lists: every pid (`proc_listpids`, `PROC_ALL_PIDS`) and the pids whose effective user is Sight's (`PROC_UID_ONLY`). On the measured Mac the second was exactly the set `proc_pid_rusage` would answer for (669 of 941). The others are counted as not readable and asked nothing. A list that fills its buffer is asked again with more room, since a full buffer may mean pids were left out. A pid listed twice is read once. A process that starts between the lists is in the second and is read. One of the person's own that ends between the first list and the second would look like another account's, so a third list of every pid is taken: a pid in the first and in neither of the later lists had ended, and is counted as exited. The lists themselves (`ProcessIDList`) are sized with room for 64 more pids than asked, and read again with twice the room when they fill it.
3. For each of the person's own pids, its counters (`proc_pid_rusage`, `RUSAGE_INFO_V6`). They carry the moment the process started (`ri_proc_start_abstime`), whether it has ended (`ri_proc_exit_abstime`), and the UUID of its executable (`ri_uuid`).
4. Reuse a held identity only for the same pid, start time and executable UUID. Leave missing paths and candidates for the macOS row (§3.5) out of `ProcessIdentityCache`. For these and other cache misses make three more calls.
   - who it is (`proc_pidinfo`, `PROC_PIDTBSDINFO`): the start time that makes the `ProcessKey`, and the name;
   - its path (`proc_pidpath`);
   - its counters again. They are kept only when both reads found the same start, so a process that ended and whose pid was given to a new process during the read never mixes the two.

| What a call said | Counted as |
|---|---|
| `EPERM`, or any error other than `ESRCH` | not readable |
| `ESRCH`, a process that has ended (an exit time, or a zombie), or a different start at the second read | exited |
| A path the system did not give, that fills the buffer up to its terminator, or that is not UTF-8 | read, with the path unknown, and asked again at the next pass |

Every call is in a public header (`<libproc.h>`, `<sys/proc_info.h>`, `<sys/resource.h>`, `<mach/mach_host.h>`). A pass runs on a serial queue of its own, off Swift's shared pool (`OffPoolReader`, `../architecture.md` §6.1), so it never holds a thread other tasks wait for, and a pass that never returned would hold one thread and nothing more.

**Why one call per known process.** The first version read who every process was, before and after its counters, for all 940 or so processes. Back to back that cost 1.3 ms a pass, but a pass every 2 seconds cost 9.6 ms of CPU, at every queue priority tried (utility, user-initiated, background). A lone pass costs several times the CPU time of one in a tight loop, presumably because it runs cold (caches, and a core at a low clock); the cause was not isolated. Spread out like that, the calls for who every process was took 2.7 ms and 0.9 ms, and the counters 5.3 ms. Limiting identity reads to cache misses saves those calls for most programs (§5).

### 3.2 CPU time is in Mach time units

`ri_user_time` and `ri_system_time` are in Mach time units, not nanoseconds; the header gives no unit. On Apple silicon a unit is 125/3 ns (`mach_timebase_info`), so reading them as nanoseconds would show 1/41.7 of the real figure. `MachTimebase` converts them, in 128-bit arithmetic so no product overflows. Checked with a busy thread of known length in §4.1.

### 3.3 What the disk and energy counters count

The header names these fields and says nothing more, so they were measured.

**Disk.** A test program wrote and read 64 MiB files in a scratch folder, reading its own counters around each step:

| Step | `ri_diskio_bytesread` | `ri_diskio_byteswritten` |
|---|---|---|
| Write 64 MiB, through the file cache, no sync | 0 | 64.00 MiB |
| Then wait 35 s, time for the system to write it out | 0 | 0 |
| Write 64 MiB with `F_FULLFSYNC` | 0 | 64.00 MiB |
| Write 64 MiB with `F_NOCACHE` | 0.01 MiB | 64.00 MiB |
| Read the file just written (in the file cache) | 0 | 0 |
| Read a file with `F_NOCACHE` | 64.00 MiB | 0 |
| Read it again (the uncached read left nothing in the cache) | 64.00 MiB | 0 |

- **A write is counted when the process writes it**, whether or not it has reached the drive, and is not counted again when the system writes it out later. It is close to a logical figure.
- **A read is counted only when it goes to storage.** Reads the file cache answers count nothing.

So the two do not measure the same thing, and neither is what the `disk.io` source measures at the drive, which also holds writes the system makes for itself and coalesced or repeated blocks. Per-process disk figures are not added up into a machine total, and no remainder is shown against `disk.io` (§7). The disk list ranks by read plus written.

**Energy.** `ri_energy_nj` is the CPU's energy for the process as the kernel estimates it, in nanojoules (the field's name). It depends on where and how fast code runs, which CPU time alone does not say. Two copies of the same busy loop for 10 s, each at 100% of a core:

| Loop | CPU | `ri_energy_nj` per second |
|---|---|---|
| Ordinary priority | 100.1% | 4.39 W |
| Under `taskpolicy -b` (background priority, which macOS runs on efficiency cores) | 99.3% | 0.19 W |

- Shown as watts: the change over the interval divided by its length.
- **Not in it:** the GPU, the Neural Engine, the display, the network and the drives, as far as can be told from a header that gives only the name. Whether work done on the GPU for a process is ever charged here is **Verify**.
- **Not Activity Monitor's Energy Impact.** That is a score with no unit and no documented formula, so nothing here can match it, and the screens must not call this figure by that name.
- `ri_billed_energy` stayed near zero for ordinary processes, including the busy loops. Not used.

### 3.4 CPU not attributed to a listed process

The machine's busy CPU over the interval, from the ticks read in the same two passes, less the CPU of every process whose rate is known:

    unattributed = (Σ busy ticks ÷ Σ all ticks) × cores − Σ known process CPU

Busy is user, system and nice, as for `cpu.usage`. The figure is CPU time that no process in the list accounts for, and nothing more can be said about whose it is. It holds:

- the CPU of processes the reader may not measure: other accounts' and the system's own;
- the kernel's time;
- the CPU of the person's own processes that ran without a rate: one that ended before the next pass (all its time since the last pass that saw it), one whose counter went backwards, and one seen for the first time that started before the previous pass.

Which part is largest depends on what the Mac is doing. On a quiet Mac, `top` put about 0.4 of a core in other accounts' processes (§2). Under work made of many short processes, such as a build, the person's own processes that end between passes can be most of it: in the review of this ticket, four one-second processes at a time left 4.3 cores unattributed before the change below, and a build by the same user up to 8 cores. So the figure is never described as other accounts' use (§8).

**A process that started between two passes** did all its counting inside the interval, so the first pass that sees it gives it rates: its whole counters divided by the interval, and its CPU leaves the remainder. "Started between" compares the process's start (`ri_proc_start_abstime`) with the previous pass's `mach_absolute_time`: the same clock on both sides. Checked: a spawned child's start fell between absolute readings taken just before and after the spawn, while the continuous clock was 174,000 s ahead from time asleep. A process keeps its start time and its counters when it starts another program, so `exec` does not disturb this. What a process does after the last pass that sees it is lost when it ends, and one that lives less than an interval may be seen by no pass at all (§7). Under a load of the test's own with four one-second processes at a time, the remainder was 3.4 cores at the median (§4.3).

It is unknown on the first pass, after a hole, when the ticks are missing, when a core came or went, and when a core's counter went backwards.

**Tolerance.** Process times are exact; the ticks are not. They are whole hundredths of a second, so each core's count can be off by a tick at each end, and on the measured Mac they fell short of the wall clock in every interval, more under load (§4.3). The busy figure is busy ticks over all ticks, not ticks against the wall clock, so missing ticks lower it only if the time they miss was busy; missing idle time would raise it, and rounding goes either way. Either can put the remainder below zero when little is unattributed. A remainder below zero by no more than the tolerance reads as zero; further below, the figures disagree and the remainder is unknown. The tolerance is the larger of one tick on every core (cores² ÷ Σ all ticks: 0.075 cores on 15 cores at 2 s) and 0.02 of a core for each core (0.30 cores on 15): the measured shortfall with some margin, which is an upper bound on the error if all the missing time was busy. That is plausible, since the shortfall grows with load, but not shown. The rounding term only wins for intervals under half a second.

It is CPU only. Footprints do not add up to `memory.used`, process disk counters are not what `disk.io` measures (§3.3), and there is no documented machine energy total, so no other list has such a line.

### 3.5 Apps, macOS and lone processes

An executable inside a folder whose name ends in `.app` belongs to the outermost such folder on its path: `/Applications/Example.app/Contents/Frameworks/Example Helper.app/Contents/MacOS/Example Helper` belongs to `Example.app`, so an app's renderers, plug-ins and login items are counted with it. The path is only split at its slash bytes, not at characters, so a slash that a combining or prepended mark joins into one character still splits it: no file is opened and nothing is built from the path. Finder and Dock keep their own rows. The group takes the bundle folder’s name without `.app`.

Outside apps, `ProcessLocation` accepts whole paths at any depth under `/System/Library/` and `/usr/libexec/`. Exclude the writable trees listed in `/usr/share/firmlinks`, fixed in code. Under the first root these are `Caches`, `Assets`, `AssetsV2`, `PreinstalledAssets`, `PreinstalledAssetsV2`, `Speech` and `CoreServices/CoreTypes.bundle/Contents/Library`. Under the second it is `cups`. Compare whole components case sensitively in UTF-8. Reject relative, missing, truncated or buffer-limit paths, NUL, empty components, `.` and `..`.

Programs under `/usr/sbin` and `/sbin` keep their own rows because a path alone cannot distinguish a service from a tool started by a person or another program, and grouping that tool under “macOS” would hide it.

Each remaining process has its own row, including tools in `/bin` and `/usr/bin`. Names never admit a process. A person can run a qualifying binary too. This subtotal cannot establish ownership, signature or responsibility for an action.

- **A group's rate is known only when the whole group is**: every member's rate is known and no process that was in it at the previous pass has ended or moved to another group by starting another program. A member that ended took its last interval's use with it, so the sum would be too low. A move across the macOS boundary, including a path lost or recovered, withholds both rows’ rates for that interval. Individual rates and CPU balance are unchanged. Memory is the sum of the members’ footprints now and memory they share is counted in each.
- **Limits.** Helpers that work for an app from outside its bundle (system services, XPC services in frameworks) are not counted with it: linking them needs the responsible process, which only an undocumented call gives (S7 §4.9, decision #15). An app shipped inside another app's bundle counts as part of the outer one. A path cut at 4,096 bytes is in no bundle. An app's totals leave out members that cannot be read, such as a daemon running as root from inside the app's own bundle: the group does not say that any are missing.

The two counter reads around an identity and path must agree on start and executable UUID (§3.1). A different UUID with the same start leaves the counters usable and the name, path and app unknown until another pass. A copy can keep the UUID. Check every candidate afresh so a copy elsewhere cannot inherit a cached place in macOS. A move into the set with an unchanged UUID can go unnoticed in a cached outsider. Neither read rules out all concurrent program changes.

### 3.6 Top N

`topProcesses(n, by:)` and `topGroups(n, by:)` order by the figure, largest first. An entry whose figure is unknown has no place: it is left out and counted in `unranked`, never put last as if it were zero. Equal figures are ordered by pid and then start time (for a group, its first member's), so an unchanged list does not shuffle between passes.

## 4. Compared with the system

### 4.1 Scale of CPU time

One thread kept busy for a known time, reading the test process's own counters through `proc_pid_rusage` and, as an independent figure in plain seconds, `getrusage(2)` (`SIGHT_MEASURE=processes`, `ProcessCostTests`):

| Kept busy for | Wall time | CPU, `proc_pid_rusage` | CPU, `getrusage` | Cores |
|---|---|---|---|---|
| 1 s | 1.000 s | 0.999 s | 0.999 s | 0.999 |
| 3 s | 3.000 s | 2.998 s | 2.998 s | 0.999 |
| 10 s | 10.000 s | 9.983 s | 9.983 s | 0.998 |

N seconds of one busy thread read as N seconds of CPU and one core, and the two interfaces agree to the millisecond. Two more runs gave 0.997 to 0.999 cores. Read as nanoseconds, the same counters would have said 0.024 s for 1 s.

### 4.2 Order against `top -U`

`top -U <the person's account>` lists the same processes Sight can read, as Activity Monitor's View > My Processes does. Five busy processes at 95%, 75%, 55%, 35% and 15% of a core, two of them also holding 3.0 GB and 2.4 GB, written in a scratch folder for the test. `top` and the reader were read over the same 10 seconds: a pass as `top` printed its second sample and another as it printed its third (`SIGHT_MEASURE=processes-compare`, `ProcessComparisonTests`). `top`'s first sample takes over a second and its second covers less than it reports (a busy loop read 85.8% there and 99.6% from the third sample on), so only the third is compared.

By CPU, share of one core over the 10 seconds:

| Place | Process | Sight | `top` |
|---|---|---|---|
| 1 | Load at 95% | 92.7% | 92.7% |
| 2 | Load at 75%, holding 2.4 GB | 66.8% | 66.7% |
| 3 | Load at 55% | 45.1% | 45.1% |
| 4 | Load at 35%, holding 0.9 GB | 26.7% | 26.7% |
| 5 | Load at 15% | 10.6% | 10.6% |

By memory, MiB:

| Place | Process | Sight | `top` |
|---|---|---|---|
| 1 | An app already running | 3,878.3 | 3,878 |
| 2 | Another app | 2,796.4 | 2,796 |
| 3 | Load holding 2.4 GB | 2,402.4 | 2,402 |
| 4 | Another app | 2,063.7 | 2,064 |
| 5 | Load holding 0.9 GB | 901.6 | 902 |

The same processes in the same order, by both measures, with the same figures to `top`'s rounding. The loads ran a little under their nominal share because each sleep overshoots. An earlier run with a throwaway probe, before the package code existed, gave the same orders, and so did a run after the changes of the review (same five loops; the figures agreed within 0.2 points by CPU and to the MiB by memory).

**Memory.** For each of the top six by memory, `ri_phys_footprint` equalled `top`'s MEM to the MiB, in the same order. `top`'s manual page calls the column "Physical memory footprint of the process".

**For a person to confirm against Activity Monitor (Verify).** Activity Monitor cannot be driven by a test here, so this step is left to a person:

1. Open Activity Monitor, choose View > My Processes, and set View > Update Frequency to 2 seconds.
2. Start a load whose processes differ clearly, for example five busy loops at different shares of a core.
3. Run the comparison test above, or a build of Sight with the vitals screens, at the same time.
4. In the CPU tab, sort by % CPU: the first five pids should be in the same order as Sight's, allowing two neighbours within a point of each other to swap.
5. In the Memory tab, sort by Memory: the first five should be in the same order, with the same figures to within Activity Monitor's rounding.
6. Write down the macOS version and the result in this section.

### 4.3 Unattributed CPU and its tolerance

150 pairs of passes 2 seconds apart in each run (`SIGHT_MEASURE=processes-tolerance`, `ProcessToleranceTests`), with no load of the test's own (other programs open, other work running), then under a load of the test's own: five busy loops at 95%, 75%, 55%, 35% and 15% of a core, and one-second busy processes started four times a second, so four ran at any moment. Cores, lowest, 1st percentile, median, 99th percentile and highest:

| Run | Figure | Lowest | 1% | Median | 99% | Highest |
|---|---|---|---|---|---|---|
| Quiet | Unattributed, before any tolerance | 0.369 | 0.377 | 0.466 | 4.047 | 10.967 |
| Quiet | Ticks on all cores against the wall clock | −0.089 | −0.089 | −0.036 | −0.006 | −0.000 |
| Own load | Unattributed, before any tolerance | 3.055 | 3.100 | 3.416 | 5.592 | 8.812 |
| Own load | Ticks on all cores against the wall clock | −0.257 | −0.243 | −0.098 | −0.029 | −0.011 |

- **The remainder never came near zero**: other accounts' processes always use some CPU. Its high points on the quiet Mac came while other work ran on the same Mac; what it was was not recorded.
- **The ticks fell short of the wall clock in every interval**: the ticks counted on all 15 cores were fewer than 100 a second a core, never more, by up to 0.089 of a core on the quiet Mac (0.006 a core) and 0.257 under the test's load (0.017 a core). Why was not found; the shortfall grows with load, and the load here switched between running and sleeping every 10 ms. The busy figure is a share of all ticks, so this lowers it, and the remainder with it, only if the missing time was busy; missing idle time would raise it. Which it is was not shown.
- **So the tolerance comes from the shortfall**, not from rounding: 0.02 of a core for each core, above the largest seen (§3.4). It is an upper bound on the busy figure's error under the assumption that all the missing time was busy: plausible, not shown. No remainder below zero was seen in any run, so none has yet been read as zero or as unknown.
- **Short processes.** Under the test's load, a remainder of 3.4 cores at the median: the four one-second processes ran four cores, and the first pass that sees a process gives it only what it used up to that pass (§3.4). A one-second process is seen by half the passes 2 seconds apart, at half its life on average, so about a quarter of their time is attributed; the rest stays in the remainder, as do about 0.4 cores of other accounts' use.

The earlier run in this ticket, with only the five busy loops and before the change for new processes: 60 passes, 0.074 to 0.500 cores, median 0.136.

## 5. Cost

**Earlier runs A and B, before the macOS subtotal.** The release tests (`SIGHT_MEASURE=processes`, `ProcessCostTests`) measured the test process's CPU time and wakeups with `proc_pid_rusage` on itself. The two five-minute runs were some hours apart, with other work running both times. Run B includes passes timed in the pass (§3.1), rates for new processes (§3.4), and a third list of pids. About 940 to 970 processes were listed, 666 to 690 read.

| What | CPU, run A | CPU, run B | Notes |
|---|---|---|---|
| First pass, nothing held yet | 6.7 ms | 5.7 ms | Four calls per process |
| A pass, 500 back to back | 0.86 ms | 1.13 ms | Run B: wall median 1.08 ms, 90th percentile 1.40 ms, longest 2.0 ms |
| A snapshot from two passes, no system calls | 0.30 ms | 0.34 ms | Rates, groups, unattributed CPU |
| A pass and its snapshot, one every 2 or 30 seconds | about 7.7 ms | about 5.3 ms | From the runs below |

| Run | Share of one core, A | Share of one core, B | Interrupt wakeups per second |
|---|---|---|---|
| Test process idle, no sampler | 0.0001% | 0.0000% | 0.01 |
| Sampler, nobody watching (every 30 s) | **0.024%** | **0.016%** | 0.06 |
| Sampler, watched (every 2 s) | **0.38%** | **0.27%** | 0.49 to 0.50 |

Package idle wakeups were 0.00 a second in every run. The two runs differ by more than the code between them: a spread-out pass costs what the Mac's state makes it cost, so treat the pair as a range.

- **Against NFR-1.** In runs A and B the sampler used 0.016% to 0.024% of a core with no list on screen and 0.27% to 0.38% while watched. The budget for the whole idle app is 0.5% at the five-second rate and 1% at the one-second rate. `SamplingRule.processes` sets the sampler's intervals.
- **One wakeup per pass**, on its own timer (§6).
- **In runs A and B a scheduled pass cost five to nine times as much as one in a tight loop.** The first design, which asked every process who it was before and after its counters, cost 9.6 ms a spread-out pass and 0.49% of a core watched (§3.1).
- What is left is mostly `proc_pid_rusage` itself. Spread out, the `RUSAGE_INFO_V6` flavor took 4.4 ms for the person's processes against 2.9 ms for `RUSAGE_INFO_V2`, which has no energy; reading energy with a second, slower schedule was not worth the code.

**M1-29, 31 December 2026.** Both release runs below requested 120 seconds per sampler state. A candidate costs four calls on each pass, three more than a cache hit.

- **Earlier, wider set of paths.** The reader measured 739 of 1,064 processes, with 325 unreadable. The first pass took 5.705 ms CPU. Over 500 consecutive passes the mean was 2.346 ms CPU, with median wall time 2.279 ms and 90th percentile 2.555 ms. Building a snapshot from two passes took 0.882 ms CPU.
- **Current rule (§3.5).** The one-minute load average at the start was 5.44. The reader measured 761 of 1,086 processes, with 325 unreadable and none exited. The first pass took 7.577 ms CPU. Over 500 consecutive passes the mean was 3.320 ms CPU. Wall time had a median of 3.348 ms, a 90th percentile of 11.482 ms and a maximum of 93.407 ms. Building a snapshot from two passes took 1.033 ms CPU.

| State | Share of one core, earlier rule | Share of one core, current rule | Interrupt wakeups per second, both runs |
|---|---|---|---|
| Idle test process | 0.0003% | 0.0002% | 0.02 |
| Every 30 seconds | 0.0186% | 0.0312% | 0.06 |
| Every 2 seconds | 0.2907% | 0.3845% | 0.48 |

Package idle wakeups were 0.00 per second throughout. These figures measure the whole sampler. One run of the current rule under a different load establishes neither a gain nor a loss.

## 6. Sampling rule

`SamplingRule.processes`: every **2 seconds** while someone looks at a list of processes, every **30 seconds** otherwise. The app says which with `setWatched(_:)`; which views count is the screens' decision (M1-10, M1-11). The app runs the sampler only while the main window or Glance is open ([views.md](../views.md) §11.6, §6.7): each holds it while open, the main window from the moment its System feed is made until the window closes and Glance from opening to closing, and the wiring counts them, so it starts when the first holds it and is cancelled when the last lets it go; with both closed it does not read at all (the M1-13 plan, and a lead's ruling on its review; Glance since M1-12's second part, a lead's ruling on its plan).

- **Why read while nobody looks, with the window or Glance open.** A list shown again, as when the window comes back from the Dock or System is chosen again, or a dropdown is opened in Glance, then has its rates at once: the first pass after `setWatched(true)` follows the last background pass by at most 30 seconds, which is continuous, so CPU, disk and energy are known on showing (averaged over up to 30 seconds) instead of a pass later. A list shows a pass only while it is at most three intervals old (6 seconds), so it waits for that first pass rather than show the background one ([views.md](../views.md) §11.5). Glance starts the sampler as it opens, before any dropdown is chosen, for this reason: the claim that comes with a dropdown that lists processes wakes it into a pass with rates. The CPU, memory, disk and battery dropdowns do; the network's lists none, so while it shows the sampler stays at every 30 seconds.
- **Why not while both are closed.** Only the main window's lists and Glance's dropdowns read processes today. Opening either with the other closed starts a new run. Rates span two passes, so the first pass gives memory but no rates (§3.1). A dropdown chosen as Glance opens can show that pass until its claim wakes the sampler. With both closed there is no sampling cost. With Glance alone the strip and network dropdown use the 30-second interval and other dropdowns use the 2-second interval. The 31 December run of the current rule measured 0.0312% and 0.3845% of one core respectively (§5). Glance's own figures are in [views.md](../views.md) §6.4.
- **Why 30 seconds then.** In earlier measurements, sampling every 10 seconds used 0.04% to 0.07% of a core for lists nobody was looking at. The earlier 30-second runs A and B used 0.016% to 0.024% (§5).
- **Why not every second.** The lists rank; they do not chart. Two seconds is quick enough for a ranking to follow a change, at half the cost of one second.
- **Holes.** A pass more than one and a half times the longer of the two intervals after the previous one (the Mac asleep, the process held up), or after a failed pass, has no rates. A change of attention wakes the schedule, so a list opened late in a long interval is read at once; it is not a hole.
- The process sampler keeps its own timer, so it adds its own wakeups (§5) rather than sharing the vitals sampler's one-second grid. Putting it on that grid is a follow-up for the sampler framework, not this ticket.

## 7. Left out, and why

| What | Why |
|---|---|
| Other accounts' processes: root's, the system accounts' (`WindowServer`, `kernel_task`, `fseventsd`) | `EPERM` to an ordinary process (§2). Their CPU is in `unattributedCPU`. Waits for the root helper (M4) |
| A CPU rate, and a place in the CPU list, for a process that lives less than one interval | A pass sees a process only if it is running at that moment. One that starts and ends between two passes is never seen; one seen once gets the CPU it used up to that pass, and what it used after is lost when it ends. That time is in the unattributed CPU (§3.4) |
| A remainder line for memory, disk or energy | No machine total defined the same way (§3.3, §3.4) |
| Activity Monitor's Energy Impact | Undocumented score with no unit (§3.3) |
| Helpers counted with the app they work for from outside its bundle | Needs the responsible process: undocumented (S7 §4.9) |
| An app's display name from its `Info.plist` | Would open files named by observed paths. The folder name stands in until actors (M2) |
| Network bytes per process | No documented source (S7 §4.2) |
| History per process | Decision #28. M2 rolls figures up per actor and session (VIT-10) |
| GPU per process | No documented per-process source; **Verify** |

## 8. For the screens

- A list says whose processes it shows. It is never titled or worded as all of the Mac's.
- Under the CPU list, the unattributed line, in cores, when it is known. It must not name an owner for the figure: it is not only other accounts' use (§3.4). Proposed wording, for the copy guide to decide: "Not in this list: 0.4 cores. Some processes can't be measured, and some start and end between updates." A remainder that reads as zero can be left out.
- No line under the memory, disk or energy lists, only the scope.
- A process whose figure is unknown is not shown as zero: `unranked` says how many were left out, for example just after the list opened or as processes start.
- Name and path are untrusted text: strip control and direction characters before display.

## 9. Verify

- The access table of §2, on each macOS release.
- **Verify M1-29 on macOS 26 and 27 as an ordinary user, then on each release.** Check the included trees against the authenticated system volume, firmlinks, writable overlays, mounts and platform signatures. Compare a service in a framework, Finder, Dock, a nested helper, Safari, a shell and a data-volume copy. Check the target spelling returned by `proc_pidpath` for symlinks, alternate case, aliases, long paths and removed files. Stop on any foreign inclusion or unverified protection.
- **Verify changes and coverage** with a controlled child running a different executable and a same-UUID copy. Compare readable membership with My Processes, check denied accounts only affect coverage and the CPU remainder, look for missing rates during churn, and repeat §5 at both intervals. Record counts and outcomes alone.
- That Activity Monitor's My Processes view orders the same five, by the steps in §4.2.
- That `ri_phys_footprint` is Activity Monitor's Memory column, beyond `top`'s MEM.
- What `ri_energy_nj` leaves out: GPU work in particular.
- That a pid is never reused within the microseconds of one read. The second read of the counters (§3.1) catches it when it is.
- Why the CPU ticks fall short of the wall clock (§4.3), and whether they do on other chips.

## 10. Tests

Scripted, in continuous integration: `ProcessPassReaderTests` (a process that cannot be read, another account's process asked nothing, one that exits between the listing and the read or during it, one of the person's own that ends between the lists, one that starts between them, a pid reused during the read or between passes, a zombie, a pid listed twice, an unreadable list, the identity cache and `exec`), `ProcessIDListTests` (a list that grows between sizing and filling), `LibprocSystemFailureTests` (`errno` read only for a failed call), `ProcessFirstPassTests` (rates for a process that started between two passes, none for one that started earlier, the interval taken in the pass), `ProcessSnapshotBuilderTests` (a reused pid across passes, a counter that went backwards, a hole, scope and coverage), `ProcessCPUBalanceTests` (with the tolerance, and a new process kept out of the remainder), `ProcessGroupingTests` (helpers inside a bundle, members that start, end or move), `ProcessRankingTests` (ties in a stable order, unknown figures counted), `AppBundleTests`, `MachTimebaseTests`, `UTF8TextTests`, `ProcessSamplerTests` (the schedule, attention, holes and failures on a manual clock), and `LibprocProcessReaderTests` (a live pass reads the test's own process, whose key matches `sysctl`'s start time). Measurements run only when asked for: `ProcessCostTests`, `ProcessComparisonTests` and `ProcessToleranceTests`.
