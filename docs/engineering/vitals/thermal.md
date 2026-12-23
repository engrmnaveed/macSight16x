# Thermal source

Ticket M1-07. The code is in [`Packages/SightVitals/Sources/SightVitals/Thermal/`](../../../Packages/SightVitals/Sources/SightVitals/Thermal/), the tests in `Packages/SightVitals/Tests/SightVitalsTests/Thermal/`. The source plugs into the sampler framework of [`architecture.md`](../architecture.md) §6. It is in the app's list of sources, and no screen shows it yet ([README.md](README.md)).

**`ThermalSource`**, id `thermal`, reads one figure: how heat affects the Mac, in macOS's own four levels. It is meant for the high temperature alert (VIT-9) and its history. **It is not a temperature**, and temperatures in degrees (VIT-6) are another source.

## 1. The metric

| Name | Value | From |
|---|---|---|
| `thermal.level` | A `ThermalLevel`: 0 nominal, 1 fair, 2 serious, 3 critical | `ProcessInfo.thermalState` |

- **The interface is documented**: `Foundation/NSProcessInfo.h`, public since macOS 10.10.3. The property is on every Mac, so the source is always available and the metric is always covered.
- **The numbers are the app's own**, because history keeps them. Each of the system's states is mapped by name, not by number.
- **A state this version of the app does not know is unknown**, never the nearest one it does.
- **Rule:** standard, every second while watched and every five seconds otherwise.
- **No notification is watched.** The header offers `thermalStateDidChangeNotification`. A read costs next to nothing (§3), so a change is found within five seconds without it.

## 2. What "nominal" does not mean

Spike S2 kept every core busy for three minutes: the processor reached 77 °C, both fans came on, and the level stayed "nominal" ([`../spikes/S2-sensors.md`](../spikes/S2-sensors.md) §4.1 and §4.6). So a nominal level does not say that the Mac is cool, and no screen may present it as a temperature. The header describes the levels by what an app should do about them: reduce background work at "fair", and use as little as possible at "critical".

## 3. Cost

Measured on 23 December 2026 on one Mac with Apple silicon, macOS 27.2.1, release build, while the Mac was very busy with other builds: 0.003 ms of CPU for one read a second, which is 0.0003% of one core while watched and less than 0.0001% otherwise. The test is the GPU source's ([gpu.md](gpu.md) §5).

## 4. **Verify** items

- **That a read sees the level change.** Nobody on this project has seen it leave "nominal", so the other three levels are tested on fixtures only. A Mac without a fan is the likeliest to show one, under a load kept up for some minutes (S2 §4.1).
