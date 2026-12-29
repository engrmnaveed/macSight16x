# Spike S2 — sensors

Ticket M0-04. Question from [`roadmap.md`](../../planning/roadmap.md) §3: which temperatures, fan speeds, power and GPU figures can be read without root on current Apple silicon, per chip generation we can test? The answer decides the scope of VIT-6 (sensors) and VIT-7 (GPU), and whether the helper is needed earlier.

Measured on 3 December 2026 (UTC) on one Mac: a MacBook Pro with an Apple M5 Pro, macOS 27.2.1, on mains power with the battery full. The probe ran as the logged-in user (an administrator account), from a terminal. No `sudo`, no entitlement, nothing installed, nothing granted. Other work, including builds, ran on the Mac at the same time; that can stretch wall times, but not the probe's own CPU time, which is what the cost figures use. The probe is [`Scripts/spikes/s2-probe`](../../../Scripts/spikes/s2-probe). Figures are from one machine on one day: treat them as sizes, not constants.

**Verify** marks what was not tested here.

## 1. The answer

**Everything VIT-6 and VIT-7 ask for can be read on this Mac without root and without asking the person for anything. Almost none of it comes through a documented interface.**

| Reading | Documented interfaces give | Without root, undocumented interfaces add |
|---|---|---|
| Temperatures | No temperature at all. A thermal level ("nominal" to "critical"), which stayed "nominal" while the CPU ran flat out at 77 °C and the fans came on | 49 usable temperatures named by part: CPU die (42), battery (6), SSD (1). Another 256 temperature keys in the SMC, with unpublished meanings |
| Fan speeds | Nothing | Number of fans, each fan's speed, minimum and maximum, from the SMC |
| Power | Battery current, and the power adapter's rating | Power per component (CPU, GPU, Neural Engine, memory), good when averaged over five seconds or more. Power drawn from the adapter (updated about once a minute). Dozens of unlabeled power, voltage and current rails |
| GPU utilization | Nothing | Utilization in percent from the GPU's registry entry, active residency from IOReport, and GPU time per process |
| GPU memory | The GPU's recommended working-set size (a capacity, not use) | Memory the GPU has in use and allocated |

Three facts carry most of the weight:

1. **Documented interfaces cover none of VIT-6 or VIT-7.** Apple publishes a thermal level and battery figures. The thermal level did not move from "nominal" under full CPU load here. Two documented thermal calls return "not found" on this Mac, and the documented battery keys for voltage and temperature are not published.
2. **Root is not needed.** `powermetrics` needs root, but the library it reads its counters from (IOReport, which it links) works for an ordinary process, and so do the SMC, the HID temperature sensors and the registry. **The helper does not need to come earlier for sensors**, and architecture's "root-only sensors" can be dropped from the helper's role.
3. **The undocumented sources differ a lot in quality.** HID sensors have names that say what they measure, but 24 of the 76 that answer on this Mac return nonsense. The SMC is the only source of fan speeds, but its keys are four-letter codes whose meanings Apple does not publish and that change between chips. IOReport gives clearly named energy counters for whole components. The registry gives GPU utilization from a documented call with undocumented key names.

Cost decides how they can be used: everything proposed, read every second, would take 1.6% of a core, more than NFR-1 allows the whole app. Read in the way §6 proposes, sensors cost 0.05% in the background and about 0.45% while a sensor view is open (§4.7).

Recommendation, in full in §12: **keep the plan, which already assumed undocumented sensor interfaces, and narrow it.** Use the documented sources first, then four undocumented ones each limited to what can be labeled honestly, on a sampling rule of their own. That is a decision for the owner, set out in §7.

## 2. How it was measured

Build the probe, then run one command per measurement. Nothing here needs `sudo`.

```
cd Scripts/spikes/s2-probe
swift build -c release
BIN="$(swift build -c release --show-bin-path)/s2-probe"
```

| Section | Command |
|---|---|
| 3 Table for this Mac | `"$BIN" table --seconds 60` |
| 4 Readings per interface | `"$BIN" list` (every reading) and `"$BIN" list --summary` (counts) |
| 4.6 Which readings are live | `"$BIN" watch --seconds 200 --interval 5`, with all 15 cores kept busy from the 15th second |
| 4.7 Cost | `"$BIN" cost --seconds 60`, or a subset with `--source` |

The load in §4.6 was 15 copies of `yes > /dev/null`, stopped afterwards. CPU time in every cost figure is the probe's own user plus system time from `proc_pid_rusage`. Two system tools were used as cross-checks: `hidutil list` (which HID services exist) and `ps -o cputime` for the HID and power daemons, whose CPU time `proc_pid_rusage` refuses to an ordinary process.

## 3. Tested Macs

One section per Mac, as printed by `s2-probe table --seconds 60`. Add yours with the command in §8.

### MacBook Pro, Apple M5 Pro, macOS 27.2.1

Cores: 5 Super, 10 Performance. Battery: yes. Fans: 2, from the SMC key FNum (undocumented).
Measured on 2026-12-03 with `s2-probe table --seconds 60`. CPU is the probe's own process from `proc_pid_rusage`, as a share of one core. Idle baseline (waking every second, reading nothing): 0.003%.

| Source | Interface | Documented | Needs | Readings | CPU per read | Every 1 s | Every 5 s | Notes |
|---|---|---|---|---|---|---|---|---|
| `thermal-state` | ProcessInfo.thermalState | Yes | nothing | 1 (thermal level 1); 0 changed in 1 s | 0.035 ms | 0.004% | 0.001% |  |
| `thermal-pressure` | notify(3) kOSThermalNotificationPressureLevelName | Yes | nothing | 1 (thermal level 1); 0 changed in 1 s | 0.054 ms | 0.005% | 0.001% |  |
| `iopm-thermal` | IOPMGetThermalWarningLevel, IOPMCopyCPUPowerStatus | Yes | nothing | unavailable: both calls fail: thermal warning level: kIOReturnNotFound; CPU power status: kIOReturnNotFound | — | — | — |  |
| `power-sources` | IOPSCopyPowerSourcesInfo (Voltage, Current, Temperature keys), IOPSCopyExternalPowerAdapterDetails | Yes | nothing | 2 (power 1, current 1); 0 changed in 1 s | 0.483 ms | 0.048% | 0.009% | answered by the power management daemon (powerd); powerd refused (runs under another account) |
| `metal` | MTLCopyAllDevices: recommendedMaxWorkingSetSize, currentAllocatedSize | Yes | nothing | 2 (gpu 2); 0 changed in 1 s | 0.038 ms | 0.004% | 0.001% |  |
| `battery-registry` | IORegistry AppleSmartBattery: Voltage, Amperage, Temperature, PowerTelemetryData | Partly: call yes, keys no | nothing | 9 (power 4, voltage 2, current 3); 0 changed in 1 s | 0.312 ms | 0.031% | 0.006% |  |
| `gpu-registry` | IORegistry IOAccelerator: PerformanceStatistics | Partly: call yes, keys no | nothing | 6 (gpu 6); 0 changed in 1 s | 0.319 ms | 0.032% | 0.006% |  |
| `gpu-clients` | IORegistry IOAccelerator children: AppUsage accumulatedGPUTime, IOUserClientCreator | Partly: call yes, keys no | nothing | 3 (gpu 3); 0 changed in 1 s | 4.752 ms | 0.475% | 0.103% |  |
| `hid-temperature` | IOHIDEventSystemClient, usage page 0xff00 usage 5, event type 15 | **No** | nothing | 76 (temperature 76); 58 changed in 1 s | 2.495 ms | 0.249% | 0.062% | one kernel call per sensor, billed to the probe |
| `hid-temperature-named` | IOHIDEventSystemClient, usage page 0xff00 usage 5, event type 15; names starting PMU tdie, gas gauge battery, NAND | **No** | nothing | 49 (temperature 49); 45 changed in 1 s | 1.967 ms | 0.197% | 0.040% | one kernel call per sensor, billed to the probe |
| `hid-electrical` | IOHIDEventSystemClient, usage page 0xff08 usages 2 and 3, event type 25 | **No** | nothing | 150 (voltage 78, current 72); 81 changed in 1 s | 5.460 ms | 0.546% | 0.109% | one kernel call per sensor, billed to the probe |
| `smc` | AppleSMC user client (IOConnectCallStructMethod, selector 2): key info, key at index, read | **No** | nothing | 400 (temperature 256, fan 9, power 48, voltage 51, current 36); 269 changed in 1 s | 8.561 ms | 0.856% | 0.159% |  |
| `smc-fans` | AppleSMC user client: FNum, then FnAc for each fan | **No** | nothing | 2 (fan 2); 0 changed in 1 s | 0.207 ms | 0.021% | 0.004% |  |
| `ioreport` | libIOReport: groups "Energy Model" and "GPU Stats", sampled as deltas | **No** | nothing | 315 (power 314, gpu 1); 160 changed in 1 s | 10.456 ms | 1.046% | 0.210% |  |
| `ioreport-components` | libIOReport: CPU Energy, GPU Energy, ANE, DRAM and GPUPH channels only | **No** | nothing | 5 (power 4, gpu 1); 4 changed in 1 s | 8.358 ms | 0.836% | 0.157% |  |

Cost detail. Wall and CPU time per read; share of one core over the run; wakeups and energy are
what `proc_pid_rusage` bills to the probe, including its idle wakeups.

| Source | Every | Reads | Wall per read, mean | Wall, 95th percentile | CPU per read | Share of a core | Wakeups per second | Energy |
|---|---|---|---|---|---|---|---|---|
| `thermal-state` | 1 s | 60 | 0.016 ms | 0.021 ms | 0.035 ms | 0.004% | 1.00 | 0.00 mW |
| `thermal-state` | 5 s | 12 | 0.015 ms | 0.021 ms | 0.036 ms | 0.001% | 0.20 | 0.00 mW |
| `thermal-pressure` | 1 s | 60 | 0.097 ms | 0.126 ms | 0.054 ms | 0.005% | 1.02 | 0.01 mW |
| `thermal-pressure` | 5 s | 12 | 0.107 ms | 0.160 ms | 0.059 ms | 0.001% | 0.20 | 0.00 mW |
| `power-sources` | 1 s | 60 | 0.938 ms | 1.156 ms | 0.483 ms | 0.048% | 1.00 | 0.11 mW |
| `power-sources` | 5 s | 12 | 0.906 ms | 1.051 ms | 0.471 ms | 0.009% | 0.22 | 0.03 mW |
| `metal` | 1 s | 60 | 0.017 ms | 0.021 ms | 0.038 ms | 0.004% | 1.00 | 0.00 mW |
| `metal` | 5 s | 12 | 0.017 ms | 0.021 ms | 0.037 ms | 0.001% | 0.20 | 0.00 mW |
| `battery-registry` | 1 s | 60 | 0.296 ms | 0.350 ms | 0.312 ms | 0.031% | 1.02 | 0.04 mW |
| `battery-registry` | 5 s | 12 | 0.278 ms | 0.319 ms | 0.294 ms | 0.006% | 0.20 | 0.01 mW |
| `gpu-registry` | 1 s | 60 | 0.301 ms | 0.363 ms | 0.319 ms | 0.032% | 1.00 | 0.05 mW |
| `gpu-registry` | 5 s | 12 | 0.296 ms | 0.351 ms | 0.313 ms | 0.006% | 0.20 | 0.01 mW |
| `gpu-clients` | 1 s | 60 | 4.739 ms | 5.922 ms | 4.752 ms | 0.475% | 1.00 | 1.45 mW |
| `gpu-clients` | 5 s | 12 | 5.122 ms | 6.300 ms | 5.133 ms | 0.103% | 0.20 | 0.28 mW |
| `hid-temperature` | 1 s | 60 | 81.633 ms | 85.812 ms | 2.495 ms | 0.249% | 1.00 | 1.72 mW |
| `hid-temperature` | 5 s | 12 | 83.260 ms | 87.465 ms | 3.079 ms | 0.062% | 0.20 | 0.14 mW |
| `hid-temperature-named` | 1 s | 60 | 38.827 ms | 40.227 ms | 1.967 ms | 0.197% | 1.00 | 0.53 mW |
| `hid-temperature-named` | 5 s | 12 | 38.210 ms | 39.963 ms | 2.018 ms | 0.040% | 0.20 | 0.08 mW |
| `hid-electrical` | 1 s | 60 | 77.140 ms | 79.298 ms | 5.460 ms | 0.546% | 1.00 | 1.42 mW |
| `hid-electrical` | 5 s | 12 | 77.785 ms | 81.098 ms | 5.454 ms | 0.109% | 0.20 | 0.29 mW |
| `smc` | 1 s | 60 | 77.830 ms | 84.395 ms | 8.561 ms | 0.856% | 1.00 | 7.76 mW |
| `smc` | 5 s | 12 | 74.904 ms | 81.319 ms | 7.944 ms | 0.159% | 0.20 | 1.49 mW |
| `smc-fans` | 1 s | 60 | 0.681 ms | 1.164 ms | 0.207 ms | 0.021% | 1.05 | 0.03 mW |
| `smc-fans` | 5 s | 12 | 0.629 ms | 1.008 ms | 0.208 ms | 0.004% | 0.22 | 0.01 mW |
| `ioreport` | 1 s | 60 | 10.463 ms | 11.785 ms | 10.456 ms | 1.046% | 1.00 | 4.18 mW |
| `ioreport` | 5 s | 12 | 10.519 ms | 11.795 ms | 10.517 ms | 0.210% | 0.22 | 0.86 mW |
| `ioreport-components` | 1 s | 60 | 8.358 ms | 9.234 ms | 8.358 ms | 0.836% | 1.02 | 1.49 mW |
| `ioreport-components` | 5 s | 12 | 7.841 ms | 9.313 ms | 7.837 ms | 0.157% | 0.20 | 0.33 mW |

## 4. Findings

### 4.1 Thermal level (documented)

| Interface | Result |
|---|---|
| `ProcessInfo.thermalState` | Works. Four levels. "Nominal" throughout, including three minutes with every core busy, the CPU die at 77 °C and both fans on |
| `kOSThermalNotificationPressureLevelName` through notify(3) | Works. Five levels on macOS. "Nominal" throughout, as above |
| `IOPMGetThermalWarningLevel` | `kIOReturnNotFound` |
| `IOPMCopyCPUPowerStatus` | `kIOReturnNotFound` |

The level is useful as a status word ("the Mac is slowing itself down to stay cool") and for VIT-9's high-temperature alert, since it is what the system itself acts on. It is not a temperature and rarely changes. The level at which it leaves "nominal" was not reached here. **Verify** on a fanless Mac under sustained load, where it should move first.

### 4.2 Temperatures

**Documented:** none. `IOPSKeys.h` documents a battery temperature key (`kIOPSTemperatureKey`) that "Apple-defined power sources will publish". On this Mac the power source publishes 17 keys and that is not one of them; neither is the documented voltage key. The battery's registry entry has no temperature property either (the probe looks for `Temperature` and `VirtualTemperature`).

**HID temperature services (undocumented).** IOKit's HID event system client lists 77 services with the vendor usage page 0xff00 and usage 5, and returns a temperature for 76 of them:

| Name on this Mac | Count | Idle | Meaning, as far as can be told |
|---|---|---|---|
| `PMU tdie1` … `PMU tdie14` | 42 (14 names, each three times) | 42–45 °C | Die temperatures. They rise with CPU load (48 → 77 °C under load) |
| `PMU tdev1` … `PMU tdev8` | 24 | −9,202 °C | Not valid on this Mac. Must be filtered out |
| `PMU tcal` | 3 | 52 °C | Unknown; constant |
| `gas gauge battery` | 6 | 25–26 °C | Battery |
| `NAND CH0 temp` | 1 | 32 °C | SSD |
| (one service) | 1 | no value | — |

The functions are exported by IOKit and listed in the SDK's stub, but the SDK has no header for them. Most of the services are published by an SMC driver (IOKit class `AppleSMCKeysEndpoint`), so the HID path and the SMC path largely read the same hardware. The HID daemon's CPU time did not move while the probe read every HID temperature and then every HID rail once a second, for 30 seconds each: the work is done in the kernel and billed to the reading process.

**SMC temperature keys (undocumented).** The SMC holds 3,613 keys on this Mac. 256 of them start with `T` (the community convention for temperature) and hold a plausible value between 1 and 150 °C. Their meanings are not published, and the hottest of them read 100 °C under load while the hottest die sensor read 77 °C, so they are not all die temperatures. Labeling them would mean guessing, per chip.

**IOReport (undocumented)** has no temperature channels: 0 of 11,850 channels carry a temperature unit.

### 4.3 Fans

**Documented:** nothing.

**SMC (undocumented):** `FNum` reports 2 fans. For each fan n, `FnAc` is the actual speed, `FnMn` the minimum (2,317 rpm) and `FnMx` the maximum (7,826 rpm), `FnTg` the target. At idle both fans read 0: the fans stop when the Mac is cool. Under full CPU load they started after about 95 seconds and settled at about 2,320 and 2,500 rpm. Reading only the fan keys needs no enumeration of the key table: read `FNum`, then `F0Ac`, `F1Ac`.

The HID sensor services include no fans. Nothing else read in this spike reports fan speed.

### 4.4 Power

| Source | Documented | What it gives | Live? |
|---|---|---|---|
| `IOPSCopyPowerSourcesInfo`, key `Current` | Yes | Battery current (0 A on mains with a full battery) | — |
| `IOPSCopyExternalPowerAdapterDetails`, key `Watts` | Yes | The adapter's rating (90 W), not what is drawn | — |
| Registry `AppleSmartBattery`, `PowerTelemetryData` | Partly | Power in from the adapter, system load, battery power, adapter loss, input voltage and current | Updated about once a minute: 7.6 → 35.4 W under load, changing at 36 s, 94 s and 156 s |
| Registry `AppleSmartBattery`, `Voltage`, `Amperage` | Partly | Battery voltage and current | — |
| IOReport "Energy Model" | No | Energy counters per component (`CPU Energy`, `GPU Energy`, `ANE0`, `DRAM0`), per cluster, per core and per block: 314 channels. Divided by the interval, power in watts | Yes, but `CPU Energy` advances in steps about every two to three seconds (below) |
| SMC `P…` keys | No | About 50 power values. One matched the registry: `PP0b` read 7.90 W when `SystemPowerIn` read 7.90 W | Mostly |
| HID usage page 0xff08 | No | 150 PMU voltage and current rails (`vbuck`, `vldo`, `ibuck`, `ildo`). Many read about 16,000, which is not a real value; units not known | Mostly |

Two things about IOReport's energy counters matter for a product:

- **`CPU Energy` moves in steps.** Read about once a second for twelve seconds, it gave 0, 0, 19.7, 0, 22.1, 0, 13.8, 24.2, 0, 13.5, 0 W: the counter is updated about every two to three seconds, so a one-second reading is either nothing or a double helping. `GPU Energy` moved on every read. Power from these counters has to be averaged over five seconds or more.
- **Names overlap and disagree.** `GPU0` and `GPU Energy` both exist and read 1.82 W and 0.82 W at the same moment; `CPU Energy` equals the sum of the cluster channels (`PCPU`, `MCPU0`, `MCPU1`: 6.09 + 0.05 + 0.60 = 6.74 W). Which channel is the right "GPU" is not documented. The cluster names (`PCPU`, `MCPU`) also do not match the names the system gives the core types through `sysctl` ("Super", "Performance").

VIT-5 (P0) already plans "power draw" from the battery registry entry. On this Mac that figure is a one-minute figure, which is fine for "drawing 14.2 W" in a dropdown and too slow for a live graph.

### 4.5 GPU

| Source | Documented | What it gives |
|---|---|---|
| Metal `recommendedMaxWorkingSetSize` | Yes | How much memory the GPU may use. Capacity, not use |
| Metal `currentAllocatedSize` | Yes | Only what the calling process has allocated |
| Registry `IOAccelerator`, `PerformanceStatistics` | Partly | `Device Utilization %`, `Renderer Utilization %`, `Tiler Utilization %`, `In use system memory`, `Alloc system memory`; also `gpu-core-count` |
| Registry children of `IOAccelerator`, `AppUsage` | Partly | GPU time per client, with the creating process's pid: 114 clients in 113 processes. Summed over one second, 28% of the interval, against 29% from `Device Utilization %` read a second earlier |
| IOReport "GPU Stats", channel `GPUPH` | No | Residency in each GPU performance state, so the share of time the GPU was active. A different measure from utilization: read together every five seconds by `watch`, the two were close (11–15% and 12–15%), but read a few seconds apart in `list` they gave 12% and 29% |

The registry is enough for VIT-7 as written ("utilization and memory"), and the per-client GPU time is what the System view's GPU panel (B16) needs to list top users by actor. The registry entry's class is chip-specific (`AGXAcceleratorG17X` here), but matching on the generic `IOAccelerator` class finds it without knowing the chip.

### 4.6 Which readings are live

`watch` read the headline values every five seconds for 200 seconds while all 15 cores were kept busy from the 15th second:

| Reading | Idle | Under load |
|---|---|---|
| Thermal state, thermal pressure | nominal, nominal | nominal, nominal |
| Hottest HID die sensor | 48–50 °C | rose steadily to 77 °C |
| Hottest SMC `T` key | 65 °C | 100 °C |
| Fans | 0, 0 rpm | 0 until about 95 s of load, then about 2,320 and 2,500 rpm |
| Power in, battery registry | 7.6 W | 35.4 W, then 32.4 and 38.5 W: one new value a minute |
| CPU power, IOReport, over each five seconds | 7–8 W | 12–27 W, alternating high and low because of the steps described in §4.4 |
| GPU utilization, registry; GPU active residency, IOReport | 13%, 11% | unchanged (the load was CPU only), except that the registry read 0% three times in a row |

Reading every source twice one second apart, the number of readings that changed is in the "Readings" column of §3. Across several runs: HID temperatures 55–58 of 76, HID rails 81–102 of 150, SMC 269–326 of 400 to 415, the GPU registry 0–5 of 6 (depending on GPU activity), the battery registry 0 of 9. IOReport ranged from 2 to 160 of 315, depending on whether a counter step fell between the two reads.

### 4.7 Cost

Full figures per source are in §3. CPU time is the probe's own process, including the work the kernel does on its behalf. The idle baseline (a process that wakes every second and reads nothing) is 0.003%.

The sets §6 proposes, read on their own:

| What is read | CPU per read | Every 1 s | Every 5 s |
|---|---|---|---|
| Thermal state and thermal pressure | 0.09 ms | 0.009% | 0.002% |
| Battery registry: power telemetry | 0.31 ms | 0.031% | 0.006% |
| GPU registry: utilization and memory | 0.32 ms | 0.032% | 0.006% |
| GPU time per client (114 clients) | 4.75 ms | 0.475% | 0.103% |
| HID temperatures named by part (49 sensors) | 1.97 ms | 0.197% | 0.040% |
| SMC fan speeds (2 keys) | 0.21 ms | 0.021% | 0.004% |
| IOReport component power (5 channels) | 8.36 ms | 0.836% | 0.157% |
| **All of the above** | **16.0 ms** | **1.6%** | **0.32%** |

For comparison, the full sets: every HID temperature 0.25% at 1 s, every HID rail 0.55%, every sensor-like SMC key (400) 0.86%, every IOReport energy channel 1.05%.

NFR-1 allows the whole app under 1% of a core at a one-second rate and under 0.5% at five seconds. So:

- **Not everything can be read every second.** The full proposed set at 1 s is 1.6%, over the whole app's budget on its own.
- **IOReport is the expensive one, and its cost does not shrink with the channel count**: 5 channels cost 8.4 ms per read against 10.5 ms for 315. The cost is in taking a sample, not in the channels kept. Whether a subscription to the energy group alone, without the GPU group, is cheaper was not measured (**Verify** in M1). Since `CPU Energy` moves in steps every two to three seconds anyway (§4.4), reading it every five seconds loses nothing: 0.16%.
- **GPU time per client is the next most expensive**, because it walks 114 registry entries. It is only needed while the GPU panel's top users are on screen.
- **What the menu bar needs is cheap.** A temperature in the menu bar every second, from the named HID sensors, is 0.2%; from one sensor per die name (14 instead of 42) it would be less (not measured). Fans and the thermal level are near free.
- **Reads block.** Wall time per read is much longer than CPU time: 39 ms for the 49 named HID sensors (about 0.8 ms each, waiting on the hardware), 78 ms for every SMC key, 8 to 10 ms for IOReport. The sampler must read sensors off the main thread, and should not read more sensors than it shows.
- No source added wakeups beyond the one-per-interval of the timer that drove it.

## 5. How likely each interface is to change

"Between versions" is a macOS update; "between chips" is a new Apple silicon generation or a Pro, Max or Ultra variant.

| Interface | Documented | Needs from the person | Between macOS versions | Between chips | Failure when it changes |
|---|---|---|---|---|---|
| `ProcessInfo.thermalState`, thermal pressure notification | Yes | Nothing | Low: public since macOS 10.10 | Low | — |
| `IOPSCopyPowerSourcesInfo` documented keys | Yes | Nothing | Low for the call. Two documented keys are already missing here | Low | Key absent |
| Metal device properties | Yes | Nothing | Low | Low | — |
| Registry `AppleSmartBattery` keys | Partly | Nothing | Medium: names are not promised | Low to medium | Key absent; no battery on desktops |
| Registry `IOAccelerator` `PerformanceStatistics` and `AppUsage` | Partly | Nothing | Medium | Medium: class name changes per GPU generation; the generic class still matches | Key absent |
| HID temperature services | No | Nothing seen. **Verify** from a signed app whose responsible process has no Input Monitoring grant: the probe ran under a terminal, whose grants it inherits | Medium: private functions, loaded by name | High: sensor names and which ones are valid differ per chip (24 of 76 invalid here) | Symbol missing, or services gone, or nonsense values |
| SMC user client | No | Nothing | Medium: nothing promises it | High for temperature and power keys; low for the fan keys `FNum`, `FnAc`, `FnMn`, `FnMx` | Service refuses to open, key missing |
| IOReport | No | Nothing | Medium: private library, but the system's own `powermetrics` links it | Medium: component channels (`CPU Energy`, `GPU Energy`, `ANE`, `DRAM`) look stable in name; per-cluster and per-core names follow the chip's layout | Library or symbol missing, channels renamed |

Nothing here asked the person for anything, showed a prompt, or needed Full Disk Access. The app is not sandboxed (`security-privacy.md`). That matters: a sandboxed app is generally not allowed to open IOKit user clients such as the SMC's without a sandbox exception (not tested here). **Verify** that the hardened runtime does not change any of this when the app, rather than the probe, does the reading.

## 6. Proposed list for VIT-6 and VIT-7

### Tier 1: documented interfaces only

| Requirement | What can be shown |
|---|---|
| VIT-6 temperatures | The thermal state as a word (four levels from `ProcessInfo.thermalState`, five from the thermal pressure notification; wording for the copy guide). No temperature in degrees |
| VIT-6 fan speeds | Nothing |
| VIT-6 power | Battery current and the adapter's rating (already VIT-5). No rails |
| VIT-7 GPU | The GPU's name and how much memory it may use. No utilization, no memory in use |
| VIT-9 high temperature alert | The thermal level leaving "nominal" |

That tier makes A7f (Sensors), the temperature item in A2 and the CPU temperature tile in B1 impossible as designed, and leaves B16's Sensors and GPU panels mostly empty.

### Tier 2: what undocumented interfaces would add

| Requirement | Reading | Source | Why this source |
|---|---|---|---|
| VIT-7 | GPU utilization; GPU memory in use; GPU time per process for top users by actor | Registry `IOAccelerator` (documented call, undocumented keys) | Public call, nothing private loaded, matches the generic class on any chip |
| VIT-5, VIT-6 | System power in, once a minute | Registry `AppleSmartBattery` (documented call, undocumented keys) | Already planned for VIT-5 |
| VIT-6 temperatures | CPU (hottest and average of the die sensors), battery, SSD | HID temperature services | The only source whose sensors are named by part. Group by name pattern, drop values outside −20 to 130 °C |
| VIT-6 fans | Number of fans; speed, minimum and maximum of each | SMC: `FNum`, `FnAc`, `FnMn`, `FnMx` only | The only source of fan speed. A long-standing naming convention, unlike the temperature and power keys |
| VIT-6 power rails | Power of CPU, GPU, Neural Engine and memory, averaged over five seconds or more | IOReport "Energy Model", the four component channels only | Named, whole-component, from the library `powermetrics` uses. Which of the two GPU channels is right needs a GPU load to settle (**Verify**) |
| (not proposed) | The other ~250 SMC temperature keys, ~50 SMC power keys, 150 HID rails, per-core energy | SMC, HID, IOReport | Meanings not published. Showing them would mean labeling guesses |

Each source sits in its own file behind a capability check, as architecture §6 already requires, so a source that stops working removes its tiles and nothing else. The tables that map sensor names to parts ("die", "battery", "SSD") are data, filled from probe tables contributed per chip (§8), not guessed.

When to read them, so that sensors stay inside NFR-1 (costs from §4.7):

| Situation | Read | Cost on this Mac |
|---|---|---|
| Always (for VIT-9 alerts and history) | Thermal level; named temperatures and fans every five seconds | 0.05% |
| A temperature in the menu bar | Named temperatures every second | 0.2% |
| Sensors dropdown (A7f) or System view (B16) open | Add fans and GPU statistics every second, component power every five seconds | about 0.45% while open |
| GPU panel's top users on screen | Add GPU time per client every five seconds | 0.1% while open |

The always-on row also feeds VIT-8's history; whether five-second sensor history is worth 0.05% is a product call, and the same set every 15 seconds would cost a third of that.

## 7. Decision for the owner

Decision #15 refused every undocumented interface for connections, because a private source there would make an incomplete view look complete. Nothing is decided for sensors. The case is different in one way that matters: if a sensor source breaks, a tile disappears; it cannot make the person believe they are covered when they are not. The cost is maintenance: someone has to notice and fix a source after a macOS update or a new chip. Being open source helps (roadmap R3).

| # | Decision | Gain | Risk | Recommendation |
|---|---|---|---|---|
| A | Read undocumented keys of documented registry entries: GPU statistics and GPU time per client, battery power telemetry | VIT-7 as written; GPU top users by actor; power in | Keys can be renamed or removed. No private code is loaded. GPU time per client costs 0.1% at five seconds | **Yes.** Tile hides when a key is missing. GPU time per client only while it is on screen |
| B | Read temperatures through the HID event system client | Temperatures by part: VIT-6, A2, A7f, B1, B16 | Private functions loaded by name; sensor names and validity vary per chip; 0.2% of a core at one second | **Yes**, limited to sensors named by part, range-checked, in one file, read off the main thread |
| C | Read fan speeds through the SMC, read-only, fan keys only | Fan speeds: VIT-6, A7f | Private protocol. Writing to the SMC is what fan control (VIT-11) would need, and is a separate, later decision | **Yes**, the four fan key patterns only, with no write command in the code |
| D | Read component power through IOReport | CPU, GPU, Neural Engine and memory power: VIT-6's "power rails" | Private library loaded with `dlopen`; the most expensive source (0.84% at one second, 0.16% at five) | **Yes**, the four component channels only, every five seconds, only while a view that shows them is open |
| E | Show SMC keys and HID rails whose meaning is not published | Long lists of numbers like other monitors show | Labels would be guesses; on this Mac some read nonsense | **No** |

If the owner says no to B to D, VIT-6 becomes tier 1 and the affected artboards (A2 temperature item, A7f, B1 CPU temperature tile, B16 Sensors panel) go back through design before their M1 tickets start.

Either way, the interface should say where these figures come from, in the plain way the product says other limits: for example, in the Sensors dropdown's footer or in Settings, "Temperatures and fan speeds come from parts of macOS that Apple does not document. They may stop working after an update." That needs a line in the copy guide.

## 8. Macs not tested

Only one Mac was tested. Sensor names, which sensors are valid, the SMC's keys and IOReport's per-core channels are expected to differ on each of these. To add one, a contributor runs, from a clone of the repository:

```
cd Scripts/spikes/s2-probe
swift build -c release
"$(swift build -c release --show-bin-path)/s2-probe" table --seconds 60 > s2-table.md
```

then reads `s2-table.md` and adds it to §3 in a pull request. It takes about half an hour and needs no `sudo`. The table names the Mac by model family, chip and macOS version only.

| Not tested | Why it matters |
|---|---|
| M1, M2, M3 and M4 families, and base M5 | Different sensor names and SMC keys per generation |
| A Max or Ultra chip | More dies, so more sensors; possibly different grouping |
| A desktop with no battery (Mac mini, Mac Studio, iMac, Mac Pro) | No battery registry entry, so no power-in figure from it; IOReport and SMC become the only power sources |
| A fanless laptop (MacBook Air) | `FNum` should read 0, so no fan tile (the copy guide already has "This Mac doesn't report fan speed."); the thermal level should be the first thing to move under load. *Asked since, on one with an M1: `FNum` is missing ([fans.md](../vitals/fans.md) §4.1), and no component's power is given ([component-power.md](../vitals/component-power.md) §1.1)* |
| macOS 26 on any of these | The product supports macOS 26 and later; every undocumented source needs checking there |
| On battery, and charging | Battery current and power telemetry were only seen on mains with a full battery |

## 9. Where this differs from the docs

| Document | Says | Found |
|---|---|---|
| architecture §2 and the process table | The helper does "root-only sensors" and "sensors that need root"; `HelperControl` has `readSensors` | No sensor read here needs root. The helper's sensor role can go |
| architecture §6, Temperatures row | "SMC and HID sensor services … **Verify** per chip generation in spike S2" | Both work without root on M5 Pro, macOS 27.2.1. Only one chip verified. Fans come only from the SMC |
| architecture §6, GPU row | "IOKit accelerator statistics. **Verify**" | Works without root: registry `PerformanceStatistics` (undocumented keys). Per-process GPU time is there too |
| architecture §6, Sampling | One second while any vitals UI is visible, five seconds otherwise | For sensors that would cost 1.6% of a core at one second. Sensors need their own rule (§6) |
| architecture §6, Per-process row | `libproc` resource usage | `proc_pid_rusage` reports `ri_user_time` and `ri_system_time` in Mach time units on Apple silicon (here 125/3 ns per unit), not nanoseconds; the header states no unit. M1's per-process CPU must convert with `mach_timebase_info` |
| copy guide §8 sample | "Fans 1,450 rpm" | On this Mac the fans' minimum is 2,317 rpm, and at idle they are stopped and read 0. The copy needs a word for stopped fans ("Fans off"), and a sample value in range |
| IOPSKeys.h | Apple-defined power sources publish `Voltage` and `Temperature` | Neither is published on this Mac |
| PRD §11 risk 3 | Sensor metrics rely partly on undocumented interfaces | Confirmed, and it is more than partly: without them VIT-6 has no temperatures or fans, VIT-7 no utilization |

This ticket may not change existing documents, so the edits are left to the lead.

## 10. Undocumented interfaces touched

| Interface | Used for | Documented alternative |
|---|---|---|
| IOKit HID event system client functions (`IOHIDEventSystemClientCreate`, `…SetMatching`, `…CopyServices`, `IOHIDServiceClientCopyProperty`, `IOHIDServiceClientCopyEvent`, `IOHIDEventGetFloatValue`) | Temperatures; PMU voltage and current rails | None for temperatures |
| AppleSMC user client parameter block and commands (read key, key at index, key info) | Fans; SMC temperature, power, voltage and current keys | None for fans |
| `libIOReport` (`IOReportCopyChannelsInGroup`, `IOReportCreateSubscription`, `IOReportCreateSamples`, `IOReportCreateSamplesDelta` and channel accessors) | Energy per component; GPU active residency | None |
| Property names of `AppleSmartBattery` and `IOAccelerator` registry entries and their children | Power telemetry; GPU utilization, memory and time per client | Battery current and adapter rating only; GPU capacity only |
| `product-name` in the device tree | Naming the model family in the probe's table | `sysctl hw.model` gives only the model identifier |

None is used by anything but the probe. Four are put to the owner in §7.

No source from GPL-licensed projects was read or adapted. The probe was written from the SDK's headers and stub files, the output of `ioreg` and `hidutil list`, and observed behavior. The SMC parameter block and the use of IOReport without root are also described in public by MIT-licensed projects (Stats, SMCKit, macmon); no code was copied from them.

## 11. Assumptions and limits

- One Mac, one macOS version, one day. On mains power, battery full. An administrator account.
- The probe ran under a terminal. macOS attributes a program to the app that started it, so a grant the terminal holds would also cover the probe. No prompt appeared and none of these interfaces is known to need one, but this was not tested from a freshly built app (§5).
- Meanings of HID and SMC names come from their names, their values and how they moved under load, not from any documentation. "Die", "battery" and "SSD" are reasonable readings of `PMU tdie`, `gas gauge battery` and `NAND CH0 temp`, nothing more.
- The load test was CPU only. GPU readings were not tested under GPU load.
- Cost figures are the probe's own process. They include work the kernel does for the probe, which is billed to it. The HID daemon's CPU time did not move during these reads; the power daemon's share of a power-source read was too small to separate from its other work.
- Other processes were busy during the measurements. Wall times may be longer than on an idle Mac.

## 12. Recommendation

**Keep the plan. Narrow it, and drop sensors from the helper.**

Keep: VIT-6 and VIT-7 in M1, from sources behind capability checks, one file each, as architecture §6 says.

Change:

1. **Decide §7** before M1's sensor and GPU tickets start. With the recommendation (A to D yes, E no), VIT-6 shows temperatures by part, fans, and four power figures; VIT-7 shows utilization, memory in use and top users by actor.
2. **Drop "sensors that need root" from the helper** (architecture §2, the process table and `HelperControl.readSensors`). The helper is not needed earlier.
3. **Make sensor name tables data**, filled from probe tables per chip (§8), so a contributor with a new Mac can add support without touching code.
4. **Give sensors their own sampling rule.** Architecture §6's rule (one second while any vitals UI is visible, five seconds otherwise) would cost 1.6% of a core for the full proposed set. Use the table at the end of §6 instead: small sets always, the rest only while shown, IOReport never faster than every five seconds, and every read off the main thread.
5. **Fix the per-process CPU unit** in M1: `proc_pid_rusage` times are in Mach time units on Apple silicon.
6. **Copy:** a word for stopped fans; a sample fan speed in range; one plain line saying where temperatures and fan speeds come from.

## 13. How this report was checked

The report was written from the probe's output. Before committing, the report and the probe's files (sources, manifest, README; not the build folder) were searched for the account name, the home folder path, the Mac's host name, its model identifier and serial number, and for UUIDs, private-range addresses and hardware (MAC) addresses:

```
F=(docs/engineering/spikes/S2-sensors.md Scripts/spikes/s2-probe/Package.swift Scripts/spikes/s2-probe/README.md Scripts/spikes/s2-probe/Sources)
grep -rn -i -E "$(id -un)|$(hostname -s)|/[U]sers/|/[h]ome/" $F
grep -rn -F "$(sysctl -n hw.model)" $F
grep -rn -E "[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}" $F
grep -rn -E "\b(10|192\.168|172\.(1[6-9]|2[0-9]|3[01]))\.[0-9]+\.[0-9]+" $F
grep -rn -E "([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}" $F
```

All return nothing. A search for the serial number, read from the platform's registry entry into a shell variable for the check only and not written anywhere, also found nothing. The probe itself never reads the serial number: from the battery entry it reads only named power keys, and IOReport group names other than a fixed list are counted, never printed, because some carry network peer addresses. Sensor and channel names in the report are the hardware's own; no process, app or host on the machine is named. The Mac is described by model family, chip and macOS version only: its memory size and GPU core count are left out.

## Index row for `spikes/README.md`

For the lead to add:

```
| S2 Sensors | [S2-sensors.md](S2-sensors.md) | [`Scripts/spikes/s2-probe`](../../../Scripts/spikes/s2-probe) |
```
