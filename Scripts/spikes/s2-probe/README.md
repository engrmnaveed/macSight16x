# s2-probe

The measuring tool for spike S2, "sensors". It answers one question: which temperature, fan, power and GPU readings can a program get on a Mac when it runs as the logged-in user, with no root, no entitlement and nothing granted, and what does each way of reading them cost?

The findings are in [`docs/engineering/spikes/S2-sensors.md`](../../../docs/engineering/spikes/S2-sensors.md). This is a throwaway tool for that report. It is not product code and nothing in the app depends on it.

## Build and run

It is its own Swift package with no dependencies.

```
cd Scripts/spikes/s2-probe
swift build -c release
BIN="$(swift build -c release --show-bin-path)/s2-probe"
"$BIN" list
```

If Xcode is installed but is not the selected developer directory, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of the `swift` commands. Do not use `sudo` for anything here.

## Add your Mac to the report

```
"$BIN" table --seconds 60 > s2-table.md
```

It takes about half an hour (two one-minute runs per source). Leave the Mac on the desk doing nothing much while it runs. The output is a Markdown section that names the Mac by model family, chip and macOS version only: paste it into the report's §3 in a pull request. Read it before you paste it.

## Commands

| Command | What it does | Time |
|---|---|---|
| `machine` | The Mac: model family, chip, macOS version, core counts, battery or not | instant |
| `list [--summary] [--source id,…]` | Every reading each interface gives, with the interface used, read twice one second apart to count the live ones | about 15 s |
| `cost [--seconds 60] [--interval s] [--source id,…]` | CPU time, wakeups and energy of reading each source every 1 s and every 5 s, from `proc_pid_rusage` of the probe itself | 2 × seconds per source |
| `table [--seconds 60] [--source id,…]` | `list` and `cost` for every source, printed as Markdown for the report | about 30 min |
| `watch [--seconds 60] [--interval 5]` | Headline readings side by side, to see which are live and whether interfaces agree. Run it while the Mac goes from idle to busy | as given |

## Sources

| Id | Interface | Documented |
|---|---|---|
| `thermal-state` | `ProcessInfo.thermalState` | Yes |
| `thermal-pressure` | notify(3) name `kOSThermalNotificationPressureLevelName` | Yes |
| `iopm-thermal` | `IOPMGetThermalWarningLevel`, `IOPMCopyCPUPowerStatus` | Yes |
| `power-sources` | `IOPSCopyPowerSourcesInfo` with the keys in `IOPSKeys.h`, `IOPSCopyExternalPowerAdapterDetails` | Yes |
| `metal` | `MTLCopyAllDevices`: working-set size and this process's own allocation | Yes |
| `battery-registry` | IORegistry `AppleSmartBattery`: named keys only | Partly: the call is documented, the keys are not |
| `gpu-registry` | IORegistry `IOAccelerator`: `PerformanceStatistics` | Partly |
| `gpu-clients` | IORegistry children of `IOAccelerator`: `AppUsage` GPU time per client | Partly |
| `hid-temperature` | HID event system client, every temperature service | **No** |
| `hid-temperature-named` | The same, only sensors whose names say which part they measure on the first tested Mac (`PMU tdie…`, `gas gauge battery`, `NAND…`) | **No** |
| `hid-electrical` | HID event system client, current and voltage services | **No** |
| `smc` | AppleSMC user client: every key that looks like a sensor | **No** |
| `smc-fans` | AppleSMC user client: the fan count and each fan's actual speed | **No** |
| `ioreport` | libIOReport: "Energy Model" and "GPU Stats" channel groups | **No** |
| `ioreport-components` | libIOReport: only the whole-component channels (`CPU Energy`, `GPU Energy`, `ANE…`, `DRAM…`) and `GPUPH` | **No** |

The `-named`, `-fans` and `-components` variants are the small sets a product would read; the others show everything there is.

## What it does and does not do

- **Read-only.** It installs nothing, loads nothing into the system, changes no setting, grants nothing and asks for no permission. It never writes to the SMC: `SMC.swift` contains the complete list of commands it can send, and all three read.
- **Nothing personal.** Readings are hardware sensor names and numbers. From the battery's registry entry it reads only named power keys, never the serial numbers stored beside them. From GPU clients it counts processes and never prints their names. IOReport group names other than a fixed list of sensor groups are counted, not printed, because some carry network peer addresses or other identifiers. The Mac is described by model family, chip and macOS version only.
- **No network.** Nothing is sent anywhere.
- **Observed text is untrusted.** Sensor names and registry strings are length-limited and stripped of control characters before printing, and are never used to build a command, a path or a pattern.
- **`watch` and load.** `watch` only reads. To see readings move, make the Mac busy yourself (for example a build) and stop it afterwards.

## Undocumented interfaces

Four files touch something Apple does not document. Each is marked `UNDOCUMENTED` in the source and in the output, and each is there to be measured, not adopted.

| File | Interface | Why it is here |
|---|---|---|
| `HIDSensors.swift` | IOKit's HID event system client functions, which have no header in the SDK, loaded with `dlsym` | Temperatures, and the PMU's current and voltage rails |
| `SMC.swift` | The AppleSMC user client's parameter block and command codes | Fans, and the SMC's own temperature and power keys |
| `IOReport.swift` | The private `libIOReport` library, loaded with `dlopen` | Energy per component (CPU, GPU, Neural Engine, memory) and GPU active residency |
| `RegistrySources.swift` | Undocumented property names of documented registry entries | Battery power telemetry, GPU utilization and memory, GPU time per client |

Nothing undocumented goes into the product without the owner's agreement (`CLAUDE.md`, "How to work").

No source from GPL-licensed projects was read or adapted. The probe was written from the SDK's public headers and stub files, the output of `ioreg` and `hidutil list`, and observed behavior. The SMC parameter block and IOReport usage are also described in public by MIT-licensed projects (Stats, SMCKit, macmon); no code was copied from them.
