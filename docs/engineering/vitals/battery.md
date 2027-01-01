# Battery and power sources

Ticket M1-06, and M1-07 for the battery's registry entry; requirement VIT-5 in [`PRD.md`](../../product/PRD.md). Two sources in [`Packages/SightVitals/Sources/SightVitals/Battery/`](../../../Packages/SightVitals/Sources/SightVitals/Battery/) plug into the sampler framework described in [`architecture.md`](../architecture.md) §6:

- **`BatterySource`**, id `battery`: the Mac's own battery. Unavailable on a Mac without one.
- **`PowerSource`**, id `power`: where the Mac's power comes from, on any Mac where the power sources interface answers: the supply, the adapter's rating, Low Power Mode, and any UPS. On a Mac with a battery, also the power the Mac draws.

They are split so a desktop keeps Low Power Mode, its supply and its UPS. Both read through one reader, on one queue, at the same rule, and share one read when they are asked together (§6).

Both read a **documented interface** first: the IOKit power sources functions and the keys in `IOKit/ps/IOPSKeys.h`. Four figures it does not give on this Mac come from **a few undocumented keys of the battery's registry entry**, which the project has decided it may read (`../../decisions.md` #42 for the power drawn, #59 for the cycle count, voltage and maximum capacity): [§2](#2-interfaces) lists every one. The battery's condition and Bluetooth device batteries are still left out ([§8](#8-left-out)).

Measured on 4 December 2026 on one Mac (the registry entry on 23 December, on the same Mac, §4 and §6): a MacBook Pro with Apple silicon, macOS 27.2.1, on its adapter with the battery full. That is the only state this Mac could be put in for the ticket; the other states are covered by fixtures with the shape of the real dictionaries and made-up values.

## 1. Metrics

**Battery** (`battery`). No instance: every metric is about the Mac's own battery.

| Name | Unit | Coverage | From |
|---|---|---|---|
| `battery.charge` | share, 0 to 1 | exact | `Current Capacity` ÷ `Max Capacity` |
| `battery.state` | state, `BatteryState` | exact | `Power Source State`, `Is Charging`, `Is Charged` ([§3](#3-how-composite-figures-are-defined)) |
| `battery.time.empty` | seconds | exact | `Time to Empty` (minutes), only while on battery |
| `battery.time.full` | seconds | exact | `Time to Full Charge` (minutes), only while charging |
| `battery.current` | amperes, signed | where published; **covered on this Mac** | `Current` (milliamperes) |
| `battery.voltage` | volts | where published; **on this Mac by the registry entry** | `Voltage` (millivolts), else the registry entry's |
| `battery.health` | state, `BatteryHealth` | where published; **not on this Mac** | `BatteryHealthCondition`, else `BatteryHealth` |
| `battery.capacity.maximum` | share, 0 to 1 | where published; **on this Mac by the registry entry** | `Nominal Capacity` ÷ `DesignCapacity`, else the same two figures of the registry entry |
| `battery.cycles` | count | where the registry entry publishes it; **covered on this Mac** | The registry entry's `CycleCount` |

**Power** (`power`). No instance, except a UPS's charge.

| Name | Unit | Instance | Coverage | From |
|---|---|---|---|---|
| `power.supply` | state, `PowerSupply` | — | exact | `IOPSGetProvidingPowerSourceType` |
| `power.adapter.rating` | watts | — | exact on a Mac with a battery or an adapter connected; **not on a desktop** | `Watts` of `IOPSCopyExternalPowerAdapterDetails`: what the adapter can give, not what is drawn |
| `power.draw` | watts | — | where the battery's registry entry publishes it; **covered on this Mac, never on a desktop** | The registry entry's `SystemLoad` (milliwatts): what the whole Mac draws |
| `power.lowpowermode` | state, `LowPowerMode` | — | exact | `ProcessInfo.isLowPowerModeEnabled` |
| `power.ups.charge` | share, 0 to 1 | the UPS's name as the system reported it, as observed text | sampled | `Current Capacity` ÷ `Max Capacity` of each source of the UPS type |

The states, as raw values:

| Enum | Values |
|---|---|
| `BatteryState` | 0 on battery, 1 charging (including finishing a charge), 2 full ("charged"), 3 on the adapter and not charging |
| `BatteryHealth` | 0 good, 1 fair, 2 poor, 3 check battery, 4 permanent failure |
| `PowerSupply` | 0 the Mac's own battery, 1 external power that is not limited (an adapter, a desktop's mains), 2 a UPS. The header treats both a battery and a UPS as limited supplies |
| `LowPowerMode` | 0 disabled (off), 1 enabled (on) |

**Coverage is decided from one read when a source is asked.** The keys the header says Apple's batteries publish give charge, state and both times on any Mac with a battery. Current, voltage, health, maximum capacity, cycles and the power drawn are covered only if their keys were in the battery's dictionary, or in its registry entry, at that moment. The adapter's rating is covered on a Mac with a battery, which runs from an adapter, or with an adapter connected when asked. A covered key that goes missing later reads `.unknown(.notReported)`; a key that appears after a source reported its coverage is left out until the source is asked again, so readings never claim more than the table. The source asks for that itself, the moment a read shows such a key (`SourceRequests.capabilitiesChanged()`, architecture §6.1): the sampler asks again, publishes the wider table, and the key is read from the next read on. A key that goes missing asks for nothing, because unknown readings are within the table. When requests for capabilities overlap, each source keeps the table of the newest request, whatever order they finish in, as the sampler does.

**A figure that does not apply now is `.unknown(.notReported)`**, not left out: the time to empty while charging, the time to full while discharging, the adapter's rating with no adapter. A chart then shows a break rather than a line drawn across the time it did not apply, and `battery.state` or `power.supply` says why. "Still estimating" reads the same way.

**Facts** that are not numbers changing over time are on `PowerFacts`, read on request with `PowerSource.facts()`: whether the Mac has a battery, and what the connected adapter reports about itself (`PowerAdapterFacts`: rated power, rated current, adapter ID, family code, revision, source), from the documented adapter keys. Serial numbers are never read. Since M1-20 the sampler keeps them (`VitalsProvider.facts(PowerFacts.self)`): the power source says they changed when a read shows the adapter or the battery come or go, which a plug or unplug's notification makes happen within a second. The battery source has no facts of its own.

**When a source cannot read.**

- The battery source reports `.unavailable(.hardwareAbsent)` when the list holds no source of the internal battery type, or only one marked not present.
- Once a read has shown a battery, a read that shows none is one failed read (`readFailed`), a gap, and the next read tries again. A single odd snapshot does not stop the source for the run.
- **Twelve such reads in a row, and no sooner than 54 seconds of sampling after the first of them**, and the battery is taken to be gone: the read that calls it gone throws `.unavailable(.hardwareAbsent)`, and the sampler stops reading the source. Every read without a battery counts. The 54 seconds are the eleven watched intervals between twelve reads, less a second, and the code derives them from the rule and the limit (`BatterySource.goneFloor`). So twelve watched reads, a minute, end at the twelfth however late each wakeup comes; reads asked for by notifications, which can come once a second, cannot call the battery gone in less than about a minute; and unwatched, twelve reads take eleven minutes, so the floor never matters. When the time since the last successful read is not known, as at the start of a run before any read has worked, the count alone decides. A passing glitch should last seconds: the IOKit header warns that finding a built-in battery "may take many seconds" at boot, and something similar may happen around a wake (not observed here). A battery that is really gone is rare, and nothing is lost by taking a minute to say so, because until then each read is only a gap. Any read that shows the battery starts the count and the floor again; a read that fails outright neither adds to the count nor resets it. The trip counts as the source's newest answer, as the sampler counts it, so it replaces the coverage the source last reported. After a trip the source comes back when its capabilities are asked again, which the sampler does every minute while a source is unavailable (architecture §6.2): a battery that is back is found within a minute and read at the next whole second, without a restart.
- **A request for capabilities that shows no battery, once one was seen, decides nothing**, as one such read decides nothing: it reports again what the source last reported. The sampler asks a source whose last read failed every minute (architecture §6.2), so without this a request that fell inside a passing glitch would call the battery gone on one snapshot and cut the twelve reads short. Only the reads count toward gone; a request neither adds to their count nor starts it again. Once the reads have called the battery gone, a request says so until a snapshot shows the battery. Rarely, the source remembers a battery from an answer the sampler threw away as older than one it had already applied, for instance when a request overlapped the read that called the battery gone: the sampler then holds the source unavailable while the source holds its readings to the battery's table. Nothing wrong is read or published meanwhile, since the sampler does not read an unavailable source, and the next request, within a minute, brings the two back in line. If the battery is in fact gone, both then say it is available until twelve more reads in a row call it gone, one to twelve minutes at the watched and unwatched rates, every read of them a gap.
- When the system gives no power source information at all, a source tries three times, a quarter of a second apart, before it reports `.unavailable(.interfaceMissing)`. During a run, the same answer is one failed read. A source whose last read failed is asked for its capabilities at the next whole minute (architecture §6.2), and that request makes its own three attempts. If all three find nothing once a request in this run has looked and found the source available, that is no more proof than one failed read (`../../decisions.md` #30 d): the last answer stands, the source stays available, its reads go on failing as gaps, and it is asked again at the next minute. Only a request that finds nothing before then reports it unavailable as `interfaceMissing`; the source is then read no more, and asked again each minute until the system answers. A request that could not look, because it was cancelled or refused behind a stuck read, may report the source available, but it does not count as having found it so. A run begins for a source when the sampler connects it (`connect(_:)`), so each run starts without that memory.
- **A request for capabilities that cannot look** learns nothing. That is a request that is cancelled, before its read, while its read is running or while it waits to try again, and one that finds the reader held by a read that has been stuck for more than a second (§6). It stops at once and reports again what the source last reported, an unavailable answer included: a Mac without a battery stays without one, a missing interface stays missing, a battery taken to be gone stays gone. Until the source is asked again, the run keeps only that last answer. Reads that never ran are not failed reads: they are never counted as attempts, so they cannot add up to a missing interface.
- Only when the source has never reported anything does such a request report it available, with the coverage every Mac or every battery gives (supply, Low Power Mode and UPS charge; charge, state and the two times), and the next read decides. The battery source then reports a missing battery as `hardwareAbsent` at once, since it has not seen one. The power source cannot tell a missing interface from one failed read, so if its very first request could not look on a Mac where the interface is missing, every read fails until it is asked again, which the sampler does at the next whole minute, as for any source whose reads fail.
- An entry with no `Type` is never guessed at: it is neither the battery nor a UPS.

## 2. Interfaces

From IOKit's power sources API, documented in the macOS SDK headers `IOKit/ps/IOPowerSources.h` and `IOKit/ps/IOPSKeys.h`, plus Foundation for Low Power Mode (`Foundation/NSProcessInfo.h`). The battery's registry entry, whose keys are not documented, has its own table below.

| Call | Used for |
|---|---|
| `IOPSCopyPowerSourcesInfo` | One snapshot of every power source, owned by the caller |
| `IOPSCopyPowerSourcesList` | The sources in that snapshot |
| `IOPSGetPowerSourceDescription` | Each source's dictionary, read one documented key at a time |
| `IOPSGetProvidingPowerSourceType` | `power.supply`: "AC Power", "Battery Power" or "UPS Power" |
| `IOPSCopyExternalPowerAdapterDetails` | `power.adapter.rating` and `PowerAdapterFacts` |
| `ProcessInfo.processInfo.isLowPowerModeEnabled` | `power.lowpowermode` |

**The battery's registry entry** (M1-07), the entry of class `AppleSmartBattery` in the I/O registry. The calls that read it are public (`IOServiceGetMatchingService`, `IORegistryEntryCreateCFProperty`, in `IOKit/IOKitLib.h`); its class and keys are not documented, so any macOS release may rename or drop them, and the figure is then simply not covered. **These keys are read, and no other:**

| Key | Unit | Used for | Allowed by |
|---|---|---|---|
| `CycleCount` | count | `battery.cycles` | `../../decisions.md` #59 |
| `Voltage` | millivolts | `battery.voltage`, where the documented key is missing | #59 |
| `BatteryData` → `NominalChargeCapacity`, `DesignCapacity` | the same unit for both | `battery.capacity.maximum`, where the documented pair is missing | #59 |
| `PowerTelemetryData` → `SystemLoad` | milliwatts | `power.draw` | #42 A |

- **Read one key at a time, never the whole entry**, because the entry also holds things that identify the battery. The registry hands over each of the two dictionaries inside it whole, so for those the rule is what is taken from them: only the keys above, and the rest is dropped with the dictionary at the end of the read. Neither had a key whose name looks identifying on this Mac. A test hands the reader a registry that notes the class and every key it is asked for, and fails on any not in the table, at either level, and on anything that walks a dictionary whole (`BatteryRegistrySnapshotTests`). It does so with each allowed key present, zero, far above any real figure, of the wrong type and missing, in every combination, so a key asked for only when another is missing is seen too. The calls themselves are in `DeviceRegistry.swift`, which names no class and no key; [gpu.md](gpu.md) §2 says how that is checked.
- **A documented key wins** wherever the battery publishes it; the registry only fills in what is missing. The two capacities always come from the same place, never one from each: the documented interface counts in percent on this Mac and the registry in the battery's own charge unit, so a mixed pair would make a share of nothing.
- **The entry is read with the documented snapshot, off the shared pool and once for both sources**, and only when that snapshot has a battery. A desktop is never asked. An entry that is missing in one read leaves its figures unknown in that read and costs the others nothing. No ordinary test sees the live read add the entry, since continuous integration has no battery; the measurement test (§6) does.
- The other figures of `PowerTelemetryData`, such as `SystemPowerIn` and `BatteryPower`, are allowed by decision #42 and not read, since nothing shows them.

**Notifications** (M1-20), from `IOKit/ps/IOPowerSources.h`, registered with notify(3) (`notify.h`: `notify_register_dispatch`, `notify_cancel`):

| Name | Header's meaning | What the source does |
|---|---|---|
| `kIOPSNotifyPowerSource` | The active power source changed, as when an adapter is connected or disconnected, or a UPS goes to battery | Asks for a read at the next whole second (`readSoon()`) |
| `kIOPSNotifyAttach` | A power source was attached or detached; the header recommends it for a battery found late at boot | Asks for its capabilities again, and for a read |

No other name is watched. `kIOPSNotifyTimeRemaining` and `kIOPSNotifyAnyPowerSource` come with every change of the estimate or of any key, which the sources' own reads cover. Each source registers both names the first time it is connected, on one serial utility queue that both sources share, and the registrations end when the source goes. A registration the system refuses is logged once, with its status number only; the source then reads on its own slots, only no sooner on an event. The proposal had one registration shared by both sources; one each keeps the rule that a registration ends with its source, for two more registrations that cost nothing while quiet. A handler only calls the run's requests.

**An attach while the battery source is unavailable** (no battery seen, or one taken to be gone) asks it again at once. If it now finds a battery, its capabilities are published and the sampler reads it at the next whole second, as it does for any source an answer takes from not read to read (architecture §6.2), rather than at its next slot, which unwatched is up to a minute away. If it still finds none, the answer stands and nothing is read. A storm of notifications is read at most once a second, and wakes the sampler at most once a second, or once more in a second for each answer that comes late (architecture §6.3). Tests fire the handlers through a seam (`NotifyCenter`) and never post a notification on the Mac running them.

`IOPSGetTimeRemainingEstimate` is **not used**. It is the whole system's estimate across every limited source (the battery and any UPS), and it says only "unlimited" on the adapter; the battery's own `Time to Empty` is what `pmset -g batt` shows, and it carries the same "still estimating" value.

**How the dictionaries are read.** Each dictionary comes from another process, the power management daemon, so it is untrusted. It is bridged to `NSDictionary` without copying and asked for one documented key at a time; a value is used only if it has the type the header gives (a boolean is not a number, a fraction is not an integer). A test records every key asked for and checks that each is one of the header's own constants, and that the serial number keys are not among them. Undocumented keys such as `LPM Active`, `DesignCycleCount` and `Battery Provides Time Remaining` are never asked for. A UPS's name is kept only as `ObservedString`.

**What this Mac publishes.** Its battery's dictionary has 17 keys. Of the documented keys the battery source reads, it publishes `Power Source State`, `Current Capacity`, `Max Capacity` (100, so capacities are in percent), `Time to Empty`, `Time to Full Charge`, `Is Charging`, `Is Charged`, `Is Present`, `Current`, `Type`, `Name` and `Power Source ID`. It does **not** publish `Voltage`, `Temperature`, `BatteryHealth`, `BatteryHealthCondition`, `DesignCapacity`, `Nominal Capacity` or `MaxErr`, although the header says Apple-defined power sources publish `Voltage`, `Temperature` and `BatteryHealthCondition` (spike S2 §9 found the same for the first two). The adapter's dictionary has the documented `AdapterID`, `Watts`, `Current` and `FamilyCode`, and several undocumented keys.

## 3. How composite figures are defined

**Charge** is `Current Capacity` ÷ `Max Capacity`, as the header suggests, for the battery and for a UPS alike. It is not reported when either is missing, `Max Capacity` is not above zero, or the share would fall outside 0 to 1: a charge above the maximum is a fault in the data.

**State** follows the battery's `Power Source State`, then its charging keys:

| `Power Source State` | `Is Charging` | `Is Charged` | `battery.state` |
|---|---|---|---|
| Battery Power | any | any | on battery |
| AC Power | true | any | charging |
| AC Power | false or missing | true | full |
| AC Power | false | false or missing | not charging |
| AC Power | missing | false or missing | not reported |
| Off Line, missing, or another value | | | not reported |

**Times** are reported only in the state the header says they are valid in: time to empty while on battery, time to full while charging. Minus one means macOS is still estimating, and any negative time is not reported. Minutes are multiplied by 60. On the adapter with the battery full, the dictionary says zero for both times; the source reports neither.

**Health** takes `BatteryHealthCondition` ("Check Battery", "Permanent Battery Failure") when it is published with a value the header lists, otherwise `BatteryHealth` ("Good", "Fair", "Poor"). Any other value is published but not reported.

**Maximum capacity** is `Nominal Capacity` ÷ `DesignCapacity`, or else the registry entry's `NominalChargeCapacity` ÷ `DesignCapacity`. Unlike the charge, a share a little above 1 is not a fault: a new battery can hold slightly more than its design capacity. Within its range (below) it is reported as 1, as macOS shows such a battery at 100%. That the registry pair gives the figure System Information shows is a **Verify** (§9).

**Cycles** are the registry entry's count as it stands. Zero is a reading, since a new battery has been through none.

**Figures that cannot be right.** The registry's keys are not documented, so a macOS release could change what one counts or in which unit, and the figure would still be a number. Each of the four figures therefore has a range (`BatteryRanges`). **One outside its range is not reported, and never cut to fit.** The range holds for the documented keys too, where a figure can come from either place:

| Metric | Reported from | to | Why these bounds |
|---|---|---|---|
| `battery.capacity.maximum` | 0.2 | 1.2 | A new battery holds a few percent more than it was made for, not a fifth more. One that holds less than a fifth hardly runs a Mac. The upper bound is six times the lower, so when one of the two capacities changes unit by ten times or more, no true share stays in range |
| `battery.voltage` | 5 V | 18 V | A laptop's battery is two to four lithium cells in a row, each from about 2.5 V (empty) to about 4.5 V (full) |
| `battery.cycles` | 0 | 10,000 | Ten times the 1,000 cycles Apple lists for its laptops' batteries, or more than 27 years of a whole cycle a day |
| `power.draw` | 0.2 W | below 999.95 W | An awake Mac draws more than 0.2 W, and a figure that came in watts instead of milliwatts falls below it. The upper bound is `SightFormatter.powerLimit`, where the formatters stop showing a power |

A battery that is truly outside its range, such as one worn to 15%, shows no figure instead of its own. A change of unit by less than about six times can still pass unseen; the comparison with System Information (§9) is what would show it.

**Power drawn** is the registry entry's `SystemLoad` ÷ 1000. The figure changes about once a minute there (spike S2 §4.4, for the same dictionary), so reads five seconds apart mostly repeat it. It is meant as the whole Mac's draw, not the adapter's input, which is another figure of the same dictionary, and not a sum over processes. How it behaves on battery and while charging is a **Verify** (§9).

**Current** is the battery's own figure, in amperes, with the sign the power source gives. The header does not say which sign means discharging, and this Mac reported zero (full, on its adapter), so the sign is a **Verify** for the test Mac.

**UPS charge** is read from each source whose `Type` is `UPS` and that is not marked absent, named by the name the system gave it. One without a name is left out; of two with the same name, the first is kept.

## 4. Compared with the system's own tools

Five reads, each followed at once by `pmset -g batt`, from the comparison test (§6):

| Figure | 16x Sight | `pmset -g batt` | Agree |
|---|---|---|---|
| Charge | 100% (1.0) | 100% | Yes, all five |
| State | full | charged | Yes, all five |
| Time remaining | none: neither time applies when full on the adapter | 0:00 remaining | By design: the header says neither time is valid in this state; `pmset` prints 0:00 |

The test fails on any other difference, including a time `pmset` shows that the source does not, so it can be run again in the other states on the test Mac: on battery, charging, held at 80%, just unplugged.

Against `system_profiler SPPowerDataType`:

| Figure | 16x Sight | System Information | Note |
|---|---|---|---|
| Fully charged, charging | full, not charging | Fully Charged: Yes, Charging: No | Agree |
| State of charge | 100% | 100% | Agree |
| Adapter | 90 W rating; adapter ID and family code as facts | Wattage 90 W, the same ID and family | Agree |
| Low Power Mode | off | No | Agree |
| Condition | not covered | Normal | No documented key gives it on this Mac |
| Maximum capacity | 100% | 100% | Agree, from the registry entry; it proves little until a battery below 100% is compared (§9) |
| Cycle count | the same number | the same number | Agree, from the registry entry |

The cost test makes the last two comparisons again wherever it is run, and prints only whether they agree. Voltage and the power drawn have no figure in System Information or `pmset` to compare with.

## 5. Sampling rule

**Every five seconds while watched, every minute otherwise**, for both sources (`PowerSourcesRead.rule`).

- The figures move slowly. Charge comes in whole percent and times in whole minutes; even fast charging moves the charge by about two percent a minute. Read every second, nearly every read would repeat the last.
- A plug or unplug does not wait for the rule: both sources ask for a read when the system posts its power source notification (§2), so it shows at the next whole second, watched or not. Reading every second instead would cost little (§6), but would wake the power management daemon five times as often to see the same event later.
- Once a minute otherwise matches the one-minute tier of the metrics store (architecture §6), so stored history loses nothing.

## 6. Cost of one read

Measured with the cost test, in a release build: 2,000 reads in a row per path, CPU time of the test process from `proc_pid_rusage`, other work running on the Mac.

| Path | CPU per read | Wall time per read | Share of one core at 1 s | at 5 s | at 60 s |
|---|---|---|---|---|---|
| Reader alone | 0.065 ms | 0.137 ms | 0.0065% | 0.0013% | 0.00011% |
| Battery source, `sample(context:)` | 0.078 ms | 0.189 ms | 0.0078% | 0.0016% | 0.00013% |
| Power source, `sample(context:)` | 0.078 ms | 0.188 ms | 0.0078% | 0.0016% | 0.00013% |

**With the registry entry** (M1-07, 23 December 2026), on the same Mac while it was very busy with other builds, so every path costs more than above and the rows compare only with each other:

| Path | CPU per read | Wall time per read | Share of one core at 1 s | at 5 s | at 60 s |
|---|---|---|---|---|---|
| Documented reader alone | 0.144 ms | 0.344 ms | 0.0144% | 0.0029% | 0.00024% |
| Registry entry reader alone | 0.045 ms | 0.050 ms | 0.0045% | 0.0009% | 0.00008% |
| Battery source, `sample(context:)` | 0.303 ms | 0.940 ms | 0.0303% | 0.0061% | 0.00051% |
| Power source, `sample(context:)` | 0.351 ms | 1.723 ms | 0.0351% | 0.0070% | 0.00058% |
| Both sources on one wakeup | 0.436 ms | 1.213 ms | 0.0436% | 0.0087% | 0.00073% |

The registry entry adds about a third to the CPU of the documented read, and no wakeup: twelve pairs of reads two seconds apart woke the process 12 times, and the same pauses with no read 13 times.

- **The two sources share one read when they are asked together** (M1-20), as they are on every wakeup of the sampler: both follow the same rule, so both are due at the same second. Each caller notes how many reads had started when it asked. When its turn on the reader comes and a read that started after that has already finished, it takes that read's snapshot and makes no call. Nobody is handed a snapshot older than their own request. Measured against the code before it, back to back on the same day, two rounds each:

  | Path | Before: CPU | After: CPU | Before: wall | After: wall |
  |---|---|---|---|---|
  | Both sources on one wakeup | 0.156 to 0.158 ms | 0.115 to 0.120 ms | 0.35 ms | 0.19 to 0.20 ms |
  | Battery source alone | 0.078 to 0.079 ms | 0.081 to 0.083 ms | 0.19 ms | 0.19 ms |
  | Power source alone | 0.076 to 0.077 ms | 0.079 to 0.080 ms | 0.18 to 0.19 ms | 0.18 ms |

  Together they cost a quarter less CPU than two reads did, and the daemon is asked once, not twice: about 0.0024% of a core while watched and 0.0002% otherwise, small beside the sampler's own 0.03% to 0.05% while every source is watched (architecture §6.5). A source read on its own (the power source on a Mac without a battery, or `facts()`) costs about 3 µs more than before: the reader's hand-off, with its answer for a cancelled caller, in place of a bare queue. Twelve pairs of reads two seconds apart woke the process 12 or 13 times, and the same pauses with no read 14 times; before the change it was 12 against 14. The reads add no wakeup.
- The daemon answers each read. Its CPU time, read from `ps` before and after an earlier run of about 4,000 reads and the build before them, rose by 0.28 s, so at most about 0.07 ms per read. Its own work in that time is included; the figure is a bound, not a measurement.
- Reads in a row may find caches warm that a read every five seconds would not. Spike S2 §3 measured 0.48 ms per read of the same calls, reading more keys, in its probe.
- Each read waits on another process, so it runs off the shared cooperative pool, through one `OffPoolReader` that the two sources share (the framework's helper, [disk.md](disk.md) §3), as architecture §6.1 asks. The pause between attempts at startup suspends; it holds no thread.

**If the power management daemon does not answer.** A call that never returns holds one thread, for both sources together.

- The other source's read waits behind it for at most a second and then fails as one failed read, a gap under the same sleep rule as the stuck read below. While the call stays stuck, every later read of either source fails at once, and its call is not made.
- Neither source is reported unavailable for it. A read that did not run shows no missing battery, so it does not count toward the twelve reads of §1, and it is not an attempt that found no power source information.
- The sampler gives the source whose own read is stuck fifteen waking seconds, then cancels that read and records a gap (`notRunning` after sleep, otherwise `sourceFailed`). The reader discards the late result. A request for capabilities has the same limit and leaves the last table in place if it runs out of time (architecture §6.2 and §6.3).
- When the call returns, the next read of each source works.

This is tested with a read held by a gate (`PowerSourcesSharedReaderTests`), not seen on a Mac: the daemon answered every read made here.

To reproduce (needs a Mac with a battery):

```
SIGHT_MEASURE=battery swift test -c release -Xswiftc -enable-testing \
    --package-path Packages/SightVitals --filter BatterySourceCostTests
```

## 7. Bluetooth and other accessories

VIT-5 asks for Bluetooth device batteries at P1. **The documented interface does not give them.** On this Mac, `pmset -g accps` lists a connected accessory with its charge, but `IOPSCopyPowerSourcesInfo` returns only the internal battery, and no public header declares a call for accessories. So the sources read no accessory: of the other entries in the list, only a UPS (a type the header documents) is read, and an entry of any other type is ignored. Private IOBluetooth properties, which other tools use for accessory batteries, are not used. Bluetooth device batteries are in §8.

## 8. Left out

**Undocumented, and not read.** Decisions #42 A and #59 allow the keys of §2's table; these are outside them, or not needed:

| Figure | Undocumented source | Why it is left out |
|---|---|---|
| Current, instant | `AppleSmartBattery` → `Amperage`, `InstantAmperage` | The documented `Current` key already gives the battery's current here |
| Condition | Not found in the registry entry | System Information shows "Condition: Normal"; no documented key and no registry key looked at here gives it |
| Adapter description | `Description`, `AdapterVoltage`, `IsWireless` in the dictionary `IOPSCopyExternalPowerAdapterDetails` returns | They would give the kind of charger, its voltage, and whether it is wireless. The call is documented; these keys are not, and no decision covers them |

**Bluetooth device batteries** (VIT-5, P1). No documented interface gives them (§7). `pmset -g accps` shows them, from an interface Apple does not publish; private IOBluetooth properties are the other route. Either is a decision for the owner.

**Left out for other reasons:**

- **Battery temperature.** `Temperature` is a documented key, not published on this Mac, and degrees are not one of this wave's units. Temperatures are VIT-6, in the sensor source.
- **More than one internal battery.** No such Mac is known; the first one present is read.

## 9. Docs and **Verify** items

- **Verify** by a person, on a Mac whose battery is below 100%: the maximum capacity is the figure System Settings (Battery, Battery Health) and System Information (Power, Health Information) show as "Maximum Capacity". The registry pair is the likeliest source of it and matches on this Mac, where both say 100%, which any pair near the design capacity would. The cost test (§6) makes the comparison and prints "agrees" or "differs", never a figure. If it differs, the project should hear of it before any screen shows the figure: a number beside Apple's own that disagrees with it would be worse than none.
- **Verify** on the test Mac: `power.draw` on battery, while charging and full on the adapter, and that it rises under load. Spike S2 saw the dictionary's adapter input follow a load about once a minute; it did not record `SystemLoad` on its own. While charging, it is expected to be well below what the adapter gives, if the charge is not part of it.
- The header's promise that Apple's batteries publish `Voltage`, `Temperature` and `BatteryHealthCondition` does not hold on this Mac, as spike S2 §9 found for the first two.
- **Do Bluetooth accessories appear in the documented power source list? No**: on this Mac an accessory that `pmset -g accps` lists is not in it (§7).
- **Verify** on the test Mac: the sign of `battery.current` while discharging and charging; every battery state against `pmset -g batt` with the comparison test.
- **Verify** on a Mac with a battery, by a person: the two notifications fire as the header says (M1-20). A worker cannot plug or unplug an adapter. Run `SIGHT_MEASURE=power-events swift test --package-path Packages/SightVitals --filter PowerEventsCheckTests`, which runs the battery and power sources in a sampler for two minutes with nobody watching, so their own reads are a minute apart, and prints each sample's second and supply. While it runs, unplug the adapter, wait ten seconds, plug it back in, and do it once more. Watch for a `power` line within about a second of each plug and unplug, with the supply going from 1 (external) to 0 (battery) and back, between the reads a minute apart. A line for each event means `kIOPSNotifyPowerSource` fires as documented; no line until the next minute means it does not, and the project should hear of it before any other name is tried. `kIOPSNotifyAttach` cannot be checked this way on a laptop; a UPS connected and disconnected would show it.
