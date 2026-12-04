# Battery and power source

Ticket M1-06, requirement VIT-5 in [`PRD.md`](../../product/PRD.md). The source is `BatterySource` in [`Packages/SightVitals/Sources/SightVitals/Battery/`](../../../Packages/SightVitals/Sources/SightVitals/Battery/), with source id `battery`. It plugs into the sampler framework described in [`architecture.md`](../architecture.md) §6.

It reads **documented interfaces only**: the IOKit power sources functions and the keys in `IOKit/ps/IOPSKeys.h`. Cycle count, power draw, battery voltage on Apple silicon, and the health figures System Information shows come only from undocumented registry keys, which wait on decision A in spike S2 §7 ([§8](#8-left-out-and-needs-a-decision)).

Measured on 4 December 2026 on one Mac: a MacBook Pro with Apple silicon, macOS 27.2.1, on its adapter with the battery full. That is the only state this Mac could be put in for the ticket; the other states are covered by fixtures with the shape of the real dictionaries and made-up values.

## 1. Metrics

Every metric is about the Mac's own battery and has no instance, except accessory charge.

| Name | Unit | Instance | Coverage | From |
|---|---|---|---|---|
| `battery.charge` | share, 0 to 1 | — | exact | `Current Capacity` ÷ `Max Capacity` |
| `battery.state` | state, `BatteryState` | — | exact | `Power Source State`, `Is Charging`, `Is Charged` ([§3](#3-how-composite-figures-are-defined)) |
| `battery.time.empty` | seconds | — | exact | `Time to Empty` (minutes), only while on battery |
| `battery.time.full` | seconds | — | exact | `Time to Full Charge` (minutes), only while charging |
| `battery.health` | state, `BatteryHealth` | — | exact where published; **not on this Mac** | `BatteryHealthCondition`, else `BatteryHealth` |
| `battery.capacity.maximum` | share, 0 to 1 | — | exact where published; **not on this Mac** | `Nominal Capacity` ÷ `DesignCapacity` |
| `battery.current` | amperes, signed | — | exact where published; **covered on this Mac** | `Current` (milliamperes) |
| `battery.voltage` | volts | — | exact where published; **not on this Mac** | `Voltage` (millivolts) |
| `battery.supply` | state, `PowerSupply` | — | exact | `IOPSGetProvidingPowerSourceType` |
| `battery.adapter.power` | watts | — | exact | `Watts` of `IOPSCopyExternalPowerAdapterDetails`: the adapter's rating, not what is drawn |
| `battery.lowpowermode` | state, `LowPowerMode` | — | exact | `ProcessInfo.isLowPowerModeEnabled` |
| `battery.accessory.charge` | share, 0 to 1 | the name the system reported, as observed text | sampled | `Current Capacity` ÷ `Max Capacity` of every other power source in the list |

The states, as raw values:

| Enum | Values |
|---|---|
| `BatteryState` | 0 on battery, 1 charging (including finishing a charge), 2 full ("charged"), 3 on the adapter and not charging |
| `BatteryHealth` | 0 good, 1 fair, 2 poor, 3 check battery, 4 permanent failure |
| `PowerSupply` | 0 the Mac's own battery, 1 external power (an adapter, or a UPS that identifies itself to macOS) |
| `LowPowerMode` | 0 disabled (off), 1 enabled (on) |

**Coverage is decided from what the battery publishes when the source is asked.** The keys the header says Apple's batteries publish give charge, state, both times, supply, adapter power and Low Power Mode on any Mac with a battery. Current, voltage, health and maximum capacity are covered only if their keys were in the battery's dictionary at that moment. A covered key that goes missing later reads `.unknown(.notReported)`; a key that appears after the source reported its coverage is left out until the source is asked again, so readings never claim more than the table.

**A figure that does not apply now is `.unknown(.notReported)`**, not left out: the time to empty while charging, the time to full while discharging, the adapter's rating with no adapter. A chart then shows a break rather than a line drawn across the time it did not apply, and `battery.state` or `battery.supply` says why. "Still estimating" reads the same way.

**Facts** that are not numbers changing over time are on `BatteryFacts`, read on request with `facts()`: whether the Mac has a battery, and what the connected adapter reports about itself (`PowerAdapterFacts`: rated power, rated current, adapter ID, family code, revision, source), from the documented adapter keys. Serial numbers are never read.

**A Mac without a battery** (a desktop, or the virtual Mac CI runs on) reports `.unavailable(.hardwareAbsent)`: the list holds no internal battery, or only one marked not present. When the system gives no power source information at all, the source reports `.unavailable(.interfaceMissing)` and a read throws `readFailed`.

## 2. Interfaces

All from IOKit's power sources API, documented in the macOS SDK headers `IOKit/ps/IOPowerSources.h` and `IOKit/ps/IOPSKeys.h`, plus Foundation for Low Power Mode (`Foundation/NSProcessInfo.h`).

| Call | Used for |
|---|---|
| `IOPSCopyPowerSourcesInfo` | One snapshot of every power source, owned by the caller |
| `IOPSCopyPowerSourcesList` | The sources in that snapshot |
| `IOPSGetPowerSourceDescription` | Each source's dictionary, read one documented key at a time |
| `IOPSGetProvidingPowerSourceType` | `battery.supply`: "AC Power", "Battery Power" or "UPS Power" |
| `IOPSCopyExternalPowerAdapterDetails` | `battery.adapter.power` and `PowerAdapterFacts` |
| `ProcessInfo.processInfo.isLowPowerModeEnabled` | `battery.lowpowermode` |

`IOPSGetTimeRemainingEstimate` is **not used**. It is the whole system's estimate across every limited source (the battery and any UPS), and it says only "unlimited" on the adapter; the battery's own `Time to Empty` is what `pmset -g batt` shows, and it carries the same "still estimating" value.

**How the dictionaries are read.** Each dictionary comes from another process, the power management daemon, so it is untrusted. It is bridged to `NSDictionary` without copying and asked for one documented key at a time; a value is used only if it has the type the header gives (a boolean is not a number, a fraction is not an integer). Undocumented keys such as `LPM Active`, `DesignCycleCount` and `Battery Provides Time Remaining`, and the serial number keys, are never asked for; a test records every key asked for and checks this. An accessory's name is kept only as `ObservedString`.

**What this Mac publishes.** Its battery's dictionary has 17 keys. Of the documented keys the source reads, it publishes `Power Source State`, `Current Capacity`, `Max Capacity` (100, so capacities are in percent), `Time to Empty`, `Time to Full Charge`, `Is Charging`, `Is Charged`, `Is Present`, `Current`, `Type`, `Name` and `Power Source ID`. It does **not** publish `Voltage`, `Temperature`, `BatteryHealth`, `BatteryHealthCondition`, `DesignCapacity`, `Nominal Capacity` or `MaxErr`, although the header says Apple-defined power sources publish `Voltage`, `Temperature` and `BatteryHealthCondition` (spike S2 §9 found the same). The adapter's dictionary has the documented `AdapterID`, `Watts`, `Current` and `FamilyCode`, and several undocumented keys.

## 3. How composite figures are defined

**Charge** is `Current Capacity` ÷ `Max Capacity`, as the header suggests. It is not reported when either is missing, `Max Capacity` is not above zero, or the share would fall outside 0 to 1.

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

**Maximum capacity** is `Nominal Capacity` ÷ `DesignCapacity`. A new battery can hold slightly more than its design capacity; that is reported as 1, as macOS shows it as 100%.

**Accessories** are every other source in the list not marked absent: a UPS (a documented type) or anything else, such as a Bluetooth accessory (a type the header does not list). Each is named by the name the system gave it. One without a name is left out; of two with the same name, the first is kept.

**Current** is the battery's own figure, in amperes, with the sign the power source gives. The header does not say which sign means discharging, and this Mac reported zero (full, on its adapter), so the sign is a **Verify** for the test Mac.

## 4. Compared with the system's own tools

Five reads, each followed at once by `pmset -g batt`, from the comparison test (§6):

| Figure | 16x Sight | `pmset -g batt` | Agree |
|---|---|---|---|
| Charge | 100% (1.0) | 100% | Yes, all five |
| State | full | charged | Yes, all five |
| Time remaining | none: neither time applies when full on the adapter | 0:00 remaining | By design: the header says neither time is valid in this state; `pmset` prints 0:00 |

The test compares charge, state and any time Sight reports with `pmset` and fails on a difference, so it can be run again in the other states on the test Mac: on battery, charging, held at 80%, just unplugged.

Against `system_profiler SPPowerDataType`:

| Figure | 16x Sight | System Information | Note |
|---|---|---|---|
| Fully charged, charging | full, not charging | Fully Charged: Yes, Charging: No | Agree |
| State of charge | 100% | 100% | Agree |
| Adapter | 90 W rating; adapter ID and family code as facts | Wattage 90 W, the same ID and family | Agree |
| Low Power Mode | off | No | Agree |
| Condition | not covered | Normal | No documented key gives it on this Mac |
| Maximum capacity | not covered | 100% | No documented key gives it on this Mac |
| Cycle count | not read | a small whole number | No documented key gives it |

## 5. Sampling rule

**Every five seconds while watched, every minute otherwise** (`BatteryCoverage.rule`).

- The figures move slowly. Charge comes in whole percent and times in whole minutes; even fast charging moves the charge by about two percent a minute. Read every second, nearly every read would repeat the last.
- Five seconds while watched shows a plug or unplug within five seconds, which a person looking at the battery tile will notice is not instant. Reading every second would cost little (§6), but would wake the power management daemon five times as often for that one event. A read when the system posts its power source notification (`kIOPSNotifyPowerSource`) would show it at once and let the rule be slower still; the framework has no way for a source to ask for a read on an event (reported as a follow-up).
- Once a minute otherwise matches the one-minute tier of the metrics store (architecture §6), so stored history loses nothing.

## 6. Cost of one read

Measured with the cost test, in a release build: 2,000 reads in a row, CPU time of the test process from `proc_pid_rusage`, other work running on the Mac.

| Path | CPU per read | Wall time per read | Share of one core at 1 s | at 5 s | at 60 s |
|---|---|---|---|---|---|
| Reader alone | 0.064 ms | 0.139 ms | 0.0064% | 0.0013% | 0.00011% |
| `sample(context:)`, through the source's queue | 0.079 ms | 0.191 ms | 0.0079% | 0.0016% | 0.00013% |

- At the proposed rule the source costs about 0.002% of a core while watched and about 0.0001% otherwise, small beside the sampler's own 0.03% to 0.05% while every source is watched (architecture §6.5).
- The daemon answers each read. Its CPU time, read from `ps` before and after the run, rose by 0.28 s over about 4,000 reads and the build before them, so at most about 0.07 ms per read. Its own work in that time is included; the figure is a bound, not a measurement.
- Reads in a row may find caches warm that a read every five seconds would not. Spike S2 §3 measured 0.48 ms per read of the same calls, reading more keys, in its probe.
- Each read waits on another process, so it runs on a serial dispatch queue of its own, off the shared cooperative pool, as architecture §6.1 asks.

To reproduce (needs a Mac with a battery):

```
SIGHT_MEASURE=battery swift test -c release -Xswiftc -enable-testing \
    --package-path Packages/SightVitals --filter BatterySourceCostTests
```

## 7. Bluetooth and other accessories

VIT-5 asks for Bluetooth device batteries at P1. Only what the documented power source list shows is read: any source there other than the Mac's own battery becomes `battery.accessory.charge`, named by the system's name for it. No accessory was in the list on this Mac during the ticket, so whether a given keyboard, mouse or headphones appears there is a **Verify** on the test Mac with each kind connected. Private IOBluetooth properties, which other tools use for accessory batteries, are not used.

Because the source is unavailable on a Mac without a battery, a desktop Mac does not show its accessories' charge, nor Low Power Mode. If that matters, accessories can move to a source of their own (a follow-up).

## 8. Left out, and needs a decision

**Undocumented keys** (decision A in spike S2 §7, not yet made). Each would be one small file beside the reader: a reader of the `AppleSmartBattery` registry entry returning its own snapshot, a function from that snapshot to readings, and its names and coverage, merged into the source's readings. Nothing in the documented reader would change. Key names below were checked on this Mac; values were not read.

| Figure VIT-5 asks for | Undocumented source | What it would give |
|---|---|---|
| Cycle count | `AppleSmartBattery` → `CycleCount` | The battery's charge cycles, as System Information shows them |
| Power draw | `AppleSmartBattery` → `PowerTelemetryData` → `SystemLoad`, `SystemPowerIn`, `BatteryPower` | What the whole Mac draws, what comes in from the adapter, and what the battery gives or takes. Updated about once a minute (spike S2 §4.4) |
| Voltage | `AppleSmartBattery` → `Voltage` | Battery voltage, which the documented `Voltage` key would give but is not published on this Mac |
| Current, instant | `AppleSmartBattery` → `Amperage`, `InstantAmperage` | The battery's current; the documented `Current` key already gives it here |
| Maximum capacity | `AppleSmartBattery` → `MaxCapacity`, or `BatteryData` → `NominalChargeCapacity` and `DesignCapacity` | The figure System Information shows as "Maximum Capacity". Which of these matches it is to be checked |
| Condition | Not found in the registry entry | System Information shows "Condition: Normal"; no documented key and no registry key looked at here gives it |
| Adapter description | `Description`, `AdapterVoltage`, `IsWireless` in the dictionary `IOPSCopyExternalPowerAdapterDetails` returns | The kind of charger, its voltage, and whether it is wireless. The call is documented; these keys are not |

**Left out for other reasons:**

- **Battery temperature.** `Temperature` is a documented key, not published on this Mac, and degrees are not one of this wave's units. Temperatures are VIT-6, in the sensor source.
- **A UPS on a desktop.** The source needs a battery of its own, so a desktop with a UPS reports unavailable.
- **More than one internal battery.** No such Mac is known; the first one present is read.

## 9. Docs and **Verify** items

- Architecture §6's table said the battery source reads "IOKit power sources and battery registry entry". It reads the power sources only, until decision A; the row now says so.
- The header's promise that Apple's batteries publish `Voltage`, `Temperature` and `BatteryHealthCondition` does not hold on this Mac, as spike S2 §9 found.
- **Verify** on the test Mac: the sign of `battery.current` while discharging and charging; every state against `pmset -g batt` with the comparison test; whether Bluetooth accessories appear in the power source list.
