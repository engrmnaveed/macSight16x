# Component power source

Ticket M1-07, requirement VIT-6 in [`PRD.md`](../../product/PRD.md). The code is in [`Packages/SightVitals/Sources/SightVitals/ComponentPower/`](../../../Packages/SightVitals/Sources/SightVitals/ComponentPower/), the tests in `Packages/SightVitals/Tests/SightVitalsTests/ComponentPower/`. The source plugs into the sampler framework of [`architecture.md`](../architecture.md) §6. It is in the app's list of sources ([README.md](README.md)).

**`ComponentPowerSource`**, id `component.power`, gives the power that the processor, the Neural Engine and the memory use. No documented interface does. It comes from the energy counters macOS keeps, read through libIOReport, **an undocumented library**, which decision #42 (group D) in [`../../decisions.md`](../../decisions.md) allows, after spike S2 ([`../spikes/S2-sensors.md`](../spikes/S2-sensors.md) §4.4): the channels of whole components only, every five seconds, and only while someone looks.

Everything here was seen on one Mac, but for §1.1, which says what a second one gave. **Verify** marks what was not tested.

## 1. Metrics

All in watts, on average over the time since the read before.

| Name | Meaning | From the channels |
|---|---|---|
| `component.power.cpu` | What the processor uses | `CPU Energy` |
| `component.power.neural` | What the Neural Engine uses | `ANE` and a number, added up |
| `component.power.memory` | What the memory uses | `DRAM` and a number, added up |

- **Rule:** every five seconds while watched, and not at all otherwise, as the decision says. So there is no history from the time when nobody looks, and no alert can rest on these figures. The power of the whole Mac is another metric, of another source, read all the time ([battery.md](battery.md)).
- **The first figure comes five to ten seconds after the source has answered**, which it does at once but for the first look of a run: that one waits for the counters to move (§5), two seconds or so. A counter says how much energy was used in all, so a figure takes two reads. The sampler's first two reads of a source can be one to four seconds apart. Over so short a time these counters give nothing or far too much (§4), so the source gives no figure for less than five seconds, and the next read covers the whole time.
- **A figure is the average of a few steps of the counters**, so it swings while the load stays the same (§4).
- **Zero is a reading for the Neural Engine and for nothing else.** It is off while no program uses it. The processor and the memory always use some power while the Mac is awake.

### 1.1 A Mac that gives none: a laptop with an M1

Seen on 29 December 2026, on a laptop with an M1 and no fan, with spike S2's probe (`Scripts/spikes/s2-probe`) and with the app at 4×:

| Asked | Answer |
|---|---|
| The group `Energy Model` | 97 channels |
| `ANE` or `DRAM` and a number | None |
| `CPU Energy` | There, and 0.00 W over a second |
| The app's reads, five seconds apart | No figure for the processor in half a minute. The source had found its counter, so it stood above zero, and it did not move from one read to the next |

- **The second alone would prove nothing**, since these counters move every two seconds or so (§4). Five seconds hold a step wherever they count, and the app had none either.
- **No other channel of the group gives the processor's power, and none counts in a unit the source does not know.** So there is nothing to add to the table of §1.
- **So a counter that is there can count nothing.** The source takes such a part as one without a counter (§5), and this Mac has no power of any part.

**Verify** on another Mac with an M1, and on this one after an update of macOS: whether that is so of the chip, or of one release on it.

## 2. What is asked of macOS, and what is not

| Asked for | Value |
|---|---|
| The channels of the group `Energy Model` | The list of them. No other group is listed |
| The group and the name of each channel in the list | To pick those of §1. The rest, 311 of 314 on this Mac, are dropped unread |
| A subscription to the channels picked | One, made when someone first looks, and dropped ten seconds after they stop |
| A report on the subscription | Each channel's counter and the unit it counts in |

The seven functions used have no header in the SDK, only their names in a stub, and what they take and give was worked out by calling them (S2 §10). They are looked up by name when they are first needed. If macOS drops one, the source is unavailable and the app starts and runs as before. The same holds for what they give: each object is asked what it is before it is used, and one of another type is treated as one that is not there. None of the seven changes anything.

**The library reports on far more than power**, and some of its other groups name devices nearby. That is why the group is fixed, why each channel is asked for its group before its name, and why the calls sit in one file, `ReportLibrary.swift`, that names no group and no channel.

**What the tests hold the source to:**

- `ComponentPowerSourceTests` runs the source through its whole life on made-up counters that note every group listed, every name picked and every subscription. It meets each part's counters present, missing, at zero, standing still, too high and in a unit it does not know, in every combination; and, a part at a time, going backwards, moving too little, without a unit, below zero and listed twice; and the library gone, refusing, giving no report, and back. Another group, or a channel outside the table, `GPU Energy` among them, fails it. It cannot meet every state there is, so code that asked for something else only in one of the others would pass it.
- `ComponentPowerSamplerTests` runs whole runs with nobody looking and fails if anything is asked for, and compares the code that makes the source with a copy.
- `ReportLibraryAnswerTests` runs the calls on made-up functions, each of which gives nothing, or something of another type, in turn. The source is then unavailable, with the reason in the log.
- `ReportLibraryTests` reads the code. It fails if another file names the library or its functions, if anything but this source is handed the library, or if the file that makes the calls holds another text or number than those it needs.
- `PinnedCodeTests` compares that file, line for line, with a copy kept in the tests. Any change fails until the copy is changed too, where a reviewer sees both.
- `Scripts/check-imports.swift` lists the seven functions, refuses every other one of the library's there, and any of them in another file.

These read the sources of the `SightVitals` target and nothing else, as [gpu.md](gpu.md) §2 says.

## 3. Which figures are believed

| Figure | Believed | Otherwise |
|---|---|---|
| The processor's power | Above 0, up to 300 W | Unknown, never cut to fit |
| The memory's power | Above 0, up to 100 W | Unknown |
| The Neural Engine's power | 0 to 100 W | Unknown |

- **The upper bounds are this project's own**, not Apple's: about what the largest Mac with Apple silicon draws as a whole for the processor, and a third of that for the other two. They catch a counter that means something else, not a figure that is a little off.
- **The unit must be one of the three known:** `mJ`, `uJ` or `nJ`. Each channel says its own, and here all three say `mJ`. One that says anything else gives no figure.
- **A part is unknown when any of its channels is odd:** below zero, listed twice, in another unit, or a counter lower than at the read before. A sum with one of them left out would be another figure under the same name.
- **A part is unknown while one of its channels is missing**, for the same reason. On a Mac with several `DRAM` or `ANE` channels the source remembers, for the run, the most a part had in one report, whether a look or a read made it, and gives the part only while it has as many. It does not give the sum of the rest as "at least" so much: neither a reading nor the row on the screen, which shows an average of several, has a way to say so.
- **A counter of the processor or of the memory that is at zero, or that has not been seen to move, counts nothing**, so the part is not covered (§5). Once it has moved in a run, one that stands still between two reads makes the figure unknown: that is a figure that did not come, and the part stays.
- **A wrong figure that is still possible passes.** Nothing compares it with the one before it, or with another source.

**Do the figures mean what their names say?** Nothing macOS ships shows them without an administrator's rights, and nobody has compared them with a tool that does. What there is, from S2 §4.4 and §4.6: `CPU Energy` was the sum of the counters of the processor's clusters at the same moment, and rose from 7 to 8 W to between 12 and 27 W when the processor was given work.

## 4. How the counters move

Measured on 23 December 2026, in one run, on one Mac with Apple silicon and macOS 27.2.1, release build, while the Mac was very busy with other builds (a load average between about 80 and 150):

| What | Result |
|---|---|
| `CPU Energy` and `DRAM0`, read five times a second for 40 seconds | Both moved 22 times, in the same reads. Half the steps came 2.1 s or more after the one before, none later than 2.4 s, and some 0.2 s after it |
| `ANE0`, in the same reads | Did not move in this run. In another run the same day it moved 18 times in 40 seconds, about 2.1 s apart as the others do |
| The processor's power, 24 figures five seconds apart | All known, between 0.92 and 1.49 times their median, and none above 15% of the bound of §3 |
| The memory's power, the same reads | All known, between 0.64 and 1.93 times their median, and none above 2% of the bound |

**A window of five seconds holds two of the larger steps or three**, so a figure can lie about a quarter off the true average while the load stays the same. The load did not stay the same in this run, so the table does not show how much of the swing is the steps'. An average over a longer time would swing less. Whether to show one is a question for the screens that will show these figures.

**The time in a figure is the sampler's at the start of the read, not the moment of the report.** A read that waited for up to a second behind another call gives a figure that is off by up to a fifth, and the next one is off by as much the other way.

## 5. When the counters are not there

| What a look finds | What the source does |
|---|---|
| Counters for at least one part | Covers the parts it found. The others are not covered, and their tiles are absent |
| A counter of the processor or of the memory that stands still for the whole look | Does not cover that part, as if it had no counter. With no other part it reports `interfaceMissing`, without looking twice more |
| No library, no channel with a name of §1, a refusal, no report, or nothing that can be used | Looks twice more, a quarter of a second apart, then reports `interfaceMissing` |
| The same, after a request in this run has found counters | The last answer stands and the reads leave gaps, until the counters are back or the run ends (decision #30 d) |

- **A look waits for a counter to move.** On one Mac the processor's stands still for good (§1.1), and one report cannot tell. So after its first report a look makes up to 18 more, a quarter of a second apart, until each of those two parts has moved once. That is four and a half seconds at the most, where the counters were never seen to stand for longer than 2.4 (§4). It is done once: a part that has moved is known to count for the rest of the run, so only the first look of a run waits. The Neural Engine is not waited for, since it can be off.
- **What the screen makes of it.** Until the source has answered, System shows no row for any power, and after that a row for each part covered ([../views.md](../views.md) §11.5). So a Mac that gives none never has one, not even a block; and "No reading" is left for a part that has counted in this run and gives no figure now.
- **A part left out this way is found when it moves.** Beside a part that is read, the next report shows it, and the source asks to be asked again as for any part that turns up later. Alone, the look a minute later finds it.
- **Unavailable, the source is asked again every minute** while someone looks, as every unavailable source is.
- **A read that gets no report** is a failed read, and so is one in which no part has a counter that can be used. The subscription is dropped, and the source asks to be asked again, which makes another.
- **A read in which a part, or one channel of a part, has gone** gives the parts that are whole, and the source looks again in the same way: at once, and then about once a minute (every 12 reads) for as long as it is gone and someone looks. The part stays covered and is unknown until it is whole again or the run ends. The first read after each of these looks gives no figure for any part, since a new subscription has nothing to compare with.
- **A part whose counters can be used only later**, when they were at zero or without a unit at first, is found in the same way. One whose channels were not in the list at all is found the next time a subscription is made for another reason, not before.
- **A read never says that the source is unavailable.** It fails, and the new subscription shows whether the counters are gone.
- The log says once why there are no figures, and nothing that was read.

## 6. Cost

Measured in the same run as §4:

| Path | CPU | Wall time | Share of one core |
|---|---|---|---|
| A report every five seconds, as the sampler makes them | 5.0 ms | 5.3 ms, 6.5 ms at worst | 0.10% while watched, nothing otherwise |
| Reports in a row, on all three channels | 4.7 ms | 4.8 ms | — |
| Reports in a row, on `CPU Energy` alone | 4.7 ms | 4.7 ms at the median | — |
| A look: the list of the group, a subscription and a first report | 67 ms | 252 ms, 546 ms at worst | — |

- **Is a subscription to the energy group alone cheaper than what S2's probe did? It looks so, by about a third.** The probe measured 7.8 ms a report at the same rate, on five channels, one of them in the group for the GPU's states. The two were measured on different days, with the Mac under different loads, so the difference is no more than an indication. S2's run was not repeated, since the app may not read that group.
- **The cost is a report's, not a channel's.** Three channels cost what one does, as S2 found for 5 and 315.
- **The look is the dearest step.** It is made once each time someone looks again after ten seconds or more. A Mac where no counter can be used makes three a minute while such a figure would be on screen, which is about 0.3% of a core. One whose counters stand still (§1.1) makes one a minute, and 18 more reports with it, which by the figures above comes to about 0.25%. The first look of a run on a Mac whose counters count makes seven or eight reports more, once: on 30 December 2026, on the Mac of §4, it took 1.8 to 2.2 seconds in five runs, and the look after it 0.09. One where a part, or a channel of it, has gone makes one a minute, about 0.1%.
- **Reads and looks leave nothing behind.** The test's process is measured before and after 1,000 reads and after 100 looks, three times over, with both of the system's ways to allocate small blocks. Over several runs of it, 1,000 reads or 100 looks added less than 1 MB each time, other rounds gave as much back, and neither grew from one round to the next. A subscription that is dropped closes its connection to the system: 50 looks left no Mach port open.
- Every call runs off Swift's shared pool, on an `OffPoolReader` of the source's own ([README.md](README.md) rule 10).

```
SIGHT_MEASURE=power swift test -c release -Xswiftc -enable-testing \
  --package-path Packages/SightVitals --filter ComponentPowerMeasurementTests
```

It is the only test that subscribes to the counters. It prints costs, when the counters move and how far the figures lie apart, never a figure in watts.

## 7. Left out

| Figure | Why it is left out |
|---|---|
| The GPU's power | Two channels carry the GPU's name, `GPU Energy` and `GPU0`, and disagreed in S2 (0.82 W and 1.82 W). It waits for a load that shows which is right ([gpu.md](gpu.md) §6) |
| The power of one core, or of a cluster of cores | Their names follow the chip's layout and are not published, and decision #42 allows whole components only |
| Every other group of the library | Not in decision #42 |

## 8. **Verify** items

- **Verify** on every other chip: that the channels are there under these names, and that they move. On an M1 they are not, or do not (§1.1). A chip made of two may count each half under a name of its own, with something before `ANE` or `DRAM`, and another chip may leave the number out. The table has neither. The part is then not covered, rather than shown at half.
- **Verify** on every new macOS release: that the seven functions are there and take what they took. A function that is gone, or that gives something of another type, makes the source unavailable. What a function takes cannot be checked: one that takes something else could end the app, and only a run of the measurement test before a release would show it.
- **Verify** against `powermetrics`, which reads the same library with an administrator's rights: the processor's and the Neural Engine's power, on a quiet Mac and under a load.
- **Seen in the signed app** with the hardened runtime, on 29 December 2026: the library loads, and macOS asks the person for nothing. **Verify** both again on every new macOS release.
- **Verify** the Neural Engine's figure under a known load. Its counter moves as the others do, but nothing is known about what used it when it did (§4).
