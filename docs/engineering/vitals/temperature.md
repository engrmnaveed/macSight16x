# Temperature source

Ticket M1-07, requirement VIT-6 in [`PRD.md`](../../product/PRD.md). The code is in [`Packages/SightVitals/Sources/SightVitals/Temperature/`](../../../Packages/SightVitals/Sources/SightVitals/Temperature/), the tests in `Packages/SightVitals/Tests/SightVitalsTests/Temperature/`. The source plugs into the sampler framework of [`architecture.md`](../architecture.md) §6. It is not in the app's list of sources yet ([README.md](README.md)), and it does not join it before the open question of §7 has an answer.

**`TemperatureSource`**, id `temperature`, reads the temperatures of the chip's die, the battery and the SSD. No documented interface gives a temperature in degrees. They come from the **undocumented HID event system client** of IOKit, which decision #42 (group B) in [`../../decisions.md`](../../decisions.md) allows, after spike S2 ([`../spikes/S2-sensors.md`](../spikes/S2-sensors.md) §4.2).

Everything here was seen on one Mac. **Verify** marks what was not tested.

## 1. Metrics

All in degrees Celsius.

| Name | Meaning | From the sensors named |
|---|---|---|
| `temperature.die` | The hottest of the sensors on the chip's die | `PMU tdie` and a number |
| `temperature.die.average` | The average of the same sensors | the same |
| `temperature.battery` | The hottest of the battery's sensors | `gas gauge battery` |
| `temperature.ssd` | The internal SSD's sensor | `NAND CH0 temp` |

- **The die is the whole chip**: processor, GPU and the rest. The sensors are numbered, and nothing says which number is where, so the figure is not the processor's temperature. "Chip" is the label proposed for it. No label is built yet.
- **Rule:** every two seconds while watched, and not at all otherwise, since a read keeps the hardware's sensors busy for tens of milliseconds (§5). So there is no history from the time when nobody looks, and no alert can rest on these figures. The high temperature alert (VIT-9) is for the thermal level ([thermal.md](thermal.md)), which is read all the time.
- **A part is known only when all its sensors answer.** The one that is silent may be the hottest, and an average over fewer sensors is another figure.

## 2. What is read, and what makes sure of it

The HID event system also carries what the keyboard and the pointer do. The source asks it for one kind of service, which has nothing to do with either, reads one property and one number from it, and never asks to be told of events.

| Asked for | Value |
|---|---|
| Services on usage page 0xff00, usage 5 | Temperature sensors, on the vendor's own page |
| The property `Product` of each | Its name. It is compared with the three names of §1 and dropped |
| An event of type 15, field 15 × 65,536 | The temperature, from the sensors whose names matched, and from no other |

**Nothing else is asked for, and tests hold the source to it:**

- `TemperatureSourceTests` runs the source through its whole life on sensors that note every match, property, event and field asked for. It meets every part present, silent, at zero, at an impossible value and missing, in every combination, so a request made only when another gives nothing is seen too. Anything outside the table above fails it, and so does a temperature read from a sensor whose name is not in the table.
- Those sensors stand in for `HIDEventSystem.swift`, the file that makes the calls, so the test cannot see what that file might ask for by itself. The file names no usage page, property or event: `HIDEventSystemTests` reads its code and fails if it holds any text but the library's path and six function names, any number but zero, or a second call of any of the six.
- A source could still ask `HIDEventSystem` itself, past the stand-in. So the same tests fail if any code of the package names it, but for the one line that hands it to this source as it is.
- They fail too if another file of the package names one of the functions, or loads any function by name.
- `Scripts/check-imports.swift` refuses the same without a build: any seventh function in that file, and any name of the interface anywhere else, in code or in a string.

**What none of them can see** is what the six functions do inside macOS. They are not documented. The names, and how they are called, are those S2 used. They also read the sources of the `SightVitals` target only, as [gpu.md](gpu.md) §2 says.

The functions are looked up by name when they are first needed, because the SDK has no header for them. If macOS drops one, the source is unavailable and the app starts and runs as before.

## 3. Which figures are believed

An undocumented sensor can come to say something else, and some do already: 24 of the 76 that S2 read gave about −9,200 °C. So a figure outside its part's range is not shown, and not cut to fit.

| Part | Believed from | to | Why the upper bound |
|---|---|---|---|
| Die | −20 | 130 | A processor switches the computer off well before this |
| Battery | −20 | 80 | Lithium cells begin to break down at about this temperature |
| SSD | −20 | 100 | The flash memory in a computer is rated for 70 to 85 °C |

- **The ranges are this project's own**, wide on purpose. They catch a figure that cannot be a temperature of that part. They do not catch one that is wrong and still possible: a battery at 25 °C given in Fahrenheit reads 77 and passes.
- **The lower bound** allows for a Mac carried in from the cold.
- **Exactly zero counts as no answer.** The function always gives a number and has no other way to say that there is none. A part at exactly 0 °C would show no figure while it stays there.

**Do the figures mean what their names say?** Nothing macOS ships shows these temperatures, so there is nothing to compare them with. Their behavior is what there is: S2 saw the hottest die sensor rise from 48 to 77 °C with every core busy (§4.6 there), and the measurement test (§5) does the same for fifteen seconds and fails if the die does not warm.

Medians of five reads, on 23 December 2026, on one Mac with Apple silicon and macOS 27.2.1:

| Metric | Change during the load | 15 s after it |
|---|---|---|
| `temperature.die` | +2.5 °C | −0.2 °C |
| `temperature.die.average` | +1.1 °C | +0.1 °C |
| `temperature.battery`, `temperature.ssd` | 0.0 °C | 0.0 °C |

The Mac was already very busy with other builds, so there was little left to add, and this run says less than S2's. It shows the direction, not the size. That the battery and the SSD did not move in half a minute says nothing about whether their figures are right (§8).

## 4. When the sensors are not there

| What a request finds | What the source does |
|---|---|
| Named sensors that give temperatures | Covers their parts. Each read asks these sensors and no others |
| No named sensor, or none that gives a temperature | Looks three times, a quarter of a second apart, then reports `interfaceMissing`; the sampler asks again every minute |
| The same, after a request in this run has found some | The part stays covered and its readings are unknown until its sensors answer or the run ends: one bad look proves nothing (decision #30 d) |

- **A read in which some sensors are silent** leaves their part unknown. One in which all are silent is a failed read. Either way the source asks to be asked again, at the first such read and about once a minute while they go on, and so finds sensors that macOS has listed anew.
- **A Mac whose sensors have other names has no temperatures here.** Names differ from chip to chip (S2 §5), and the table grows only from names recorded on a real Mac, never from a guess.
- A request reads each named sensor once: at launch, after a late wake, and once a minute while the source is unavailable or failing. That is the only reading done with nobody looking.

## 5. Cost

Measured in the same run as §3's figures, release build, 49 sensors:

| Path | CPU | Wall time | Share of one core |
|---|---|---|---|
| One read every two seconds, as the sampler makes them | 2.1 ms | 42 ms, 79 ms at worst | 0.10% while watched, nothing otherwise |
| Listing the sensors and their names, which each request does | 4.0 ms | 16 ms, 114 ms at worst | — |

The first row agrees with S2's 1.97 ms and 39 ms. A Mac whose sensors have other names lists them three times a minute, which is about 0.02% of a core.

A read waits on the hardware for much longer than it computes, so every one runs off Swift's shared pool, on an `OffPoolReader` of the source's own ([README.md](README.md) rule 10).

```
SIGHT_MEASURE=temperature swift test -c release -Xswiftc -enable-testing \
  --package-path Packages/SightVitals --filter TemperatureMeasurementTests
```

It is the only test that opens the HID event system. It prints costs and changes, never a temperature.

## 6. Left out

| Figure | Why it is left out |
|---|---|
| The temperature of the GPU, of the enclosure, or of one core | No sensor is named for them |
| `PMU tdev…`, `PMU tcal` | The first give impossible values on the Mac S2 used, the second a constant. What either measures is not known |
| The SMC's temperature keys | Their meanings are not published, and decision #42 (E) shows no value whose meaning is not |
| Voltages and currents on the same HID page family | Their units are not known (S2 §4.4), and decision #42 (E) covers them too |

## 7. Open question: does macOS ask for a permission?

macOS guards the keyboard's and the pointer's events with the Input Monitoring permission. S2 read the temperature sensors without a prompt, but from a program started in a terminal, which can use the terminal's own permissions. **So it is not known whether the signed app, with no such permission, can read these sensors, and whether macOS would show a prompt.** The hardened runtime has not been tried either.

The product must not ask for Input Monitoring: it would be asking to watch the keyboard in order to show a temperature. If macOS prompts, the source stays out of the app. That is why it is not wired in, and why a person has to run a signed, hardened build once before it is.

## 8. **Verify** items

- **Verify** by a person, with a signed and hardened build that has never been given Input Monitoring: that no prompt appears, that the app is not listed under Input Monitoring in System Settings, and that the temperatures appear (§7).
- **Verify** on every new chip: which names its sensors have. On a Mac where none match, the measurement test says so.
- **Verify** on every new macOS release: that the six functions are still there. An ordinary test looks them up, without calling them, and fails when one is gone.
- **Verify** the battery's and the SSD's figures against something that measures them. Nothing on this project has.
