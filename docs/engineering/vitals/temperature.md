# Temperature source

Ticket M1-07, requirement VIT-6 in [`PRD.md`](../../product/PRD.md). The code is in [`Packages/SightVitals/Sources/SightVitals/Temperature/`](../../../Packages/SightVitals/Sources/SightVitals/Temperature/), the tests in `Packages/SightVitals/Tests/SightVitalsTests/Temperature/`. The source plugs into the sampler framework of [`architecture.md`](../architecture.md) §6. It is in the app's list of sources ([README.md](README.md)), by a change that is merged only after the run that §7 asks for.

**`TemperatureSource`**, id `temperature`, reads the temperatures of the battery, of the SSD, and of a set of numbered sensors whose place in the Mac is not known. No documented interface gives a temperature in degrees. They come from the HID event system client of IOKit, **an interface that is undocumented where it matters**, which decision #42 (group B) in [`../../decisions.md`](../../decisions.md) allows, after spike S2 ([`../spikes/S2-sensors.md`](../spikes/S2-sensors.md) §4.2).

Everything here was seen on one Mac. **Verify** marks what was not tested.

## 1. Metrics

All in degrees Celsius.

| Name | Meaning | From the sensors named |
|---|---|---|
| `temperature.hottest` | The hottest of every sensor below. Covered on a Mac that has any of them | all three |
| `temperature.sensors.hottest` | The hottest of the numbered sensors | `PMU tdie` and a number |
| `temperature.sensors.average` | The average of the same sensors | the same |
| `temperature.battery` | The hottest of the battery's sensors | `gas gauge battery` |
| `temperature.ssd` | The internal SSD's sensor | `NAND CH0 temp` |

**What the numbered sensors measure:**

- **Known:** macOS lists 42 of them on the Mac S2 used, under 14 names, each three times. They warm when the processor works. Under load the hottest of them read 77 °C, while the hottest of the SMC's temperature keys, whose meanings are not published, read 100 °C (S2 §4.2).
- **Not known:** what "PMU" and "die" stand for in the names, where the sensors sit, and which number is where.
- **An inference, not checked:** a PMU is usually a power management unit, and three units with the same sensors would explain why each name comes three times. The figures would then be the temperatures of those chips and not of the processor, which would also explain why something else on the Mac read so much hotter.

So nothing may call them the temperature of the processor, of the chip or of its die: not a metric's name, not a label, not a sentence. No label is built yet.

- **Rule:** every two seconds while watched, and not at all otherwise, since a read keeps the hardware's sensors busy for tens of milliseconds (§5). So there is no history from the time when nobody looks, and no alert can rest on these figures. The high temperature alert (VIT-9) is for the thermal level ([thermal.md](thermal.md)), which is read all the time.
- **A part is known only when all the sensors counted on answer** (§4). The one that is silent may be the hottest, and an average over fewer sensors is another figure. For the same reason `temperature.hottest` is known only when the sensors of every part answer. If one falls silent for good, that figure is unknown until the app starts again, and the other parts' figures go on.
- **`temperature.hottest` is not the hottest place in the Mac.** S2 saw a key without a published meaning read 100 °C while the hottest of these read 77.

## 2. What is read, and what makes sure of it

The HID event system also carries what the keyboard and the pointer do. The source asks it for one kind of service, which has nothing to do with either, reads its name, its identifier and one temperature from it, and never asks to be told of events.

| Asked for | Value |
|---|---|
| Services on usage page 0xff00, usage 5 | Temperature sensors, on the vendor's own page |
| Whether each service listed is of that kind | Asked before anything else. One that is not is asked for nothing more, not even its name |
| The property `Product` of each | Its name. It is compared with the three names of §1 and dropped |
| The identifier of its entry in the I/O registry | A number that tells one sensor from another (§4), asked only of the sensors whose names matched. It is the same for every process and holds until the Mac restarts, so it does not identify the Mac. It is kept in memory, and never logged or stored |
| An event of type 15, field 15 × 65,536 | The temperature, from the sensors whose names matched, and from no other |

**Why each service is checked.** The function that says which services to list is undocumented and does not say whether it was heeded. If a macOS release stopped heeding it, the list would hold the keyboards and the pointers too. `IOHIDServiceClientConformsTo` is documented, so the check does not rest on the undocumented part.

**Eight functions are used:**

| Function | Where it is described |
|---|---|
| `IOHIDEventSystemClientCopyServices` | In the SDK's header `IOKit/hidsystem/IOHIDEventSystemClient.h`. It is called as declared |
| `IOHIDServiceClientConformsTo`, `IOHIDServiceClientCopyProperty`, `IOHIDServiceClientGetRegistryID` | In `IOKit/hidsystem/IOHIDServiceClient.h`. They are called as declared |
| `IOHIDEventSystemClientCreate`, `IOHIDEventSystemClientSetMatching`, `IOHIDServiceClientCopyEvent`, `IOHIDEventGetFloatValue` | Nowhere. IOKit exports them and no header has them |

The four are looked up by name when they are first needed. If macOS drops one, the source is unavailable and the app starts and runs as before.

**The documented way to make a client does not give temperatures.** The header offers `IOHIDEventSystemClientCreateSimpleClient`. It was tried on 23 December 2026, on one Mac with macOS 27.2.1, from a program started in a terminal:

| Client | Services listed | Of the right kind | With a known name | That gave an event |
|---|---|---|---|---|
| `…Create`, with the match | 77 | 77 | 49 | 49 |
| `…CreateSimpleClient`, with the match | 77 | 77 | 49 | **0** |
| `…CreateSimpleClient`, without it | 242 | 77 | 49 | **0** |

Asked again once a second for ten seconds, the simple client's services still gave no event. So the undocumented `…Create` stays.

**Nothing else is asked for, and tests hold the source to it:**

- `TemperatureSourceTests` runs the source through its whole life on sensors that note every match, kind, property, event and field asked for. It meets every part present, silent, at zero, at an impossible value and missing, in every combination, so a request made only when another gives nothing is seen too. The made-up system always lists a keyboard and two pointers as well, one of them under a sensor's name. Anything outside the first table above fails the test. So does a temperature read from a sensor whose name is not in the table, and anything asked of a service before it was checked.
- Those sensors stand in for `HIDEventSystem.swift`, the file that makes the calls, so the test cannot see what that file might ask for by itself. The file names no usage page, property or event, and `PinnedCodeTests` compares its code, line for line, with a copy kept in the tests. Any change to it fails until the copy is changed too, where a reviewer sees both.
- A source could still ask `HIDEventSystem` itself, past the stand-in. So `HIDEventSystemTests` reads the package's code and fails if any of it names that type, but for the one line that hands it to this source as it is.
- It fails too if another file of the package names one of the functions, or loads any function by name.
- `Scripts/check-imports.swift` refuses the same without a build: any ninth function in that file, and any name of the interface anywhere else, in code or in a string.

**What none of them can see** is what the functions do inside macOS. The four are not documented; their names, and how they are called, are those S2 used. The tests also read the sources of the `SightVitals` target only, as [gpu.md](gpu.md) §2 says.

## 3. Which figures are believed

An undocumented sensor can come to say something else, and some do already: 24 of the 76 that S2 read gave about −9,200 °C. So a figure outside its part's range is not shown, and not cut to fit.

| Part | Believed from | to | Why the upper bound |
|---|---|---|---|
| Numbered sensors | −20 | 130 | Computer chips are rated to about 125 °C at the most |
| Battery | −20 | 80 | Lithium cells begin to break down at about this temperature |
| SSD | −20 | 100 | The flash memory in a computer is rated for 70 to 85 °C |

- **The ranges are this project's own**, wide on purpose. The reasons given are general knowledge, not figures from Apple. They catch a figure that cannot be a temperature of that part. They do not catch one that is wrong and still possible: a battery at 25 °C given in Fahrenheit reads 77 and passes.
- **A sensor stuck at a believable figure is not noticed.** Nothing compares a reading with the ones before it.
- **The lower bound** allows for a Mac carried in from the cold.
- **Exactly zero counts as no answer.** The function always gives a number and has no other way to say that there is none. A part at exactly 0 °C would show no figure while it stays there.

**Do the figures mean what their names say?** Nothing macOS ships shows these temperatures, so there is nothing to compare them with. Their behavior is what there is: S2 saw the hottest numbered sensor rise from 48 to 77 °C with every core busy (§4.6 there). That is the evidence.

The measurement test (§5) tries the same for fifteen seconds and fails if the sensors do not warm. It was run twice on 23 December 2026, on one Mac with Apple silicon and macOS 27.2.1, and **the second run failed**. Changes, from medians of five reads:

| Metric | Run 1: during the load | 15 s after it | Run 2: during the load | 15 s after it |
|---|---|---|---|---|
| `temperature.sensors.hottest` | +2.5 °C | −0.2 °C | −0.6 °C | +1.0 °C |
| `temperature.sensors.average` | +1.1 °C | +0.1 °C | −0.2 °C | +0.4 °C |
| `temperature.battery` | 0.0 °C | 0.0 °C | 0.0 °C | 0.0 °C |
| `temperature.ssd` | 0.0 °C | 0.0 °C | −2.0 °C | −2.0 °C |

That Mac was very busy with other builds during both runs, with a load average of about 140 in the second, so the test had little or no load to add. **Neither run is evidence, for or against.** The test needs a Mac that is otherwise quiet, and has not had one yet (§8).

## 4. When it looks, and which sensors it counts on

**Only while someone looks.** The source is one that is used only while watched (README.md rule 18). It makes its client and looks at the sensors when a temperature is first on screen in a run, not at launch and not after a wake with nobody watching. Ten seconds after the last view that shows one has closed, it lets go of the client and of every service. If macOS ever asked the person for a permission here, it would be when they open something that shows a temperature.

**A look** lists the sensors, reads each named one, and looks at the silent ones twice more, a quarter of a second apart. It is made when the watching begins and nothing is held, at once when a sensor counted on falls silent, and about once a minute while one is silent or left out.

| What a look finds | What the source does |
|---|---|
| A named sensor that gives a temperature | Counts on it until the run ends. While it is silent its part is unknown, for as long as that lasts |
| A named sensor that has given none in this run | Leaves it out, so that it cannot hide its part for ever, and looks for it once a minute. Once it answers, it is counted on |
| No named sensor that gives a temperature, in a run in which none has | Reports `interfaceMissing`. The sampler asks again every minute while watched |
| The same, in a run in which some have | The parts stay covered and unknown until their sensors answer or the run ends: one bad look proves nothing (decision #30 d) |

- **A read in which some sensors are silent** leaves their part unknown. One in which all are silent is a failed read.
- **Sensors are told apart by their identifiers,** since their names repeat. So a sensor that begins to answer does not pass for one that has fallen silent, whether both happen during one look or while nobody looks. On the Mac tried, the 49 sensors had 49 different identifiers, the same in a second client and after five seconds. A sensor without one is passed over.
- **Sensors that macOS has listed anew** have new identifiers, so they can only be counted. They take the place of the old ones once as many of them answer as were ever counted on. **One case goes unseen:** a sensor is no longer listed at all, and another of its part, silent until then, begins to answer. The part then looks whole.
- **A figure can be the hottest of the others for up to a minute.** That is so when a sensor was silent in every look so far and then answers. While it is left out, nothing says that it is.
- **A Mac whose sensors have other names has no temperatures here.** Names differ from chip to chip (S2 §5), and the table grows only from names recorded on a real Mac, never from a guess.

## 5. Cost

Measured on the Mac of §3, release build, 49 sensors, while it was very busy with other builds. Runs 1 and 2 are those of §3. Run 2 includes the check of each service's kind, and run 3, made later the same day, also the identifier (§2), which a look asks of each named sensor once:

| Path | CPU, runs 1 to 3 | Wall time | Share of one core |
|---|---|---|---|
| One read every two seconds, as the sampler makes them | 2.1 ms, 1.7 ms, 1.4 ms | 42 ms, 34 ms and 33 ms, 79 ms at worst | 0.07 to 0.10% while watched, nothing otherwise |
| Listing the sensors, their names and identifiers, which each look does | 4.0 ms, 3.4 ms, 3.2 ms | 16 ms, 8 ms and 8 ms, 114 ms at worst | — |

What the identifiers add does not show in these runs.

The first row agrees with S2's 1.97 ms and 39 ms. A Mac whose sensors have other names lists them three times a minute while a temperature would be on screen, which is about 0.02% of a core.

A read waits on the hardware for much longer than it computes, so every one runs off Swift's shared pool, on an `OffPoolReader` of the source's own ([README.md](README.md) rule 10).

```
SIGHT_MEASURE=temperature swift test -c release -Xswiftc -enable-testing \
  --package-path Packages/SightVitals --filter TemperatureMeasurementTests
```

It is the only test that opens the HID event system. It prints costs and changes, never a temperature.

## 6. Left out

| Figure | Why it is left out |
|---|---|
| The temperature of the processor, of the GPU, of the enclosure, or of one core | No sensor is named for them |
| `PMU tdev…`, `PMU tcal` | The first give impossible values on the Mac S2 used, the second a constant. What either measures is not known |
| The SMC's temperature keys | Their meanings are not published, and decision #42 (E) shows no value whose meaning is not |
| Voltages and currents on the same HID page family | Their units are not known (S2 §4.4), and decision #42 (E) covers them too |

## 7. Open question: does macOS ask for a permission?

macOS guards the keyboard's and the pointer's events with the Input Monitoring permission. S2 read the temperature sensors without a prompt, but from a program started in a terminal, which can use the terminal's own permissions. **So it is not known whether the signed app, with no such permission, can read these sensors, and whether macOS would show a prompt.** The hardened runtime has not been tried either. The client the source needs is not the kind Apple offers to ordinary apps (§2), so what holds for that kind need not hold here.

The product must not ask for Input Monitoring: it would be asking to watch the keyboard in order to show a temperature. If macOS prompts, the source stays out of the app. That is why a person has to run a signed, hardened build of the change that wires it in once, before that change is merged.

## 8. **Verify** items

- **Verify** by a person, with a signed and hardened build that has never been given Input Monitoring: that no prompt appears when a temperature is first shown, that the app is not listed under Input Monitoring in System Settings, and that the temperatures appear (§7).
- **Verify** what the numbered sensors measure (§1). Something that heats the processor and not its power supply, or the other way round, would tell the two apart, as would a published description of the names. Until then the inference stays an inference.
- **Verify** on a Mac with nothing else running: that the numbered sensors warm under load, with the measurement test (§3, §5).
- **Verify** on every new chip: which names its sensors have. On a Mac where none match, the measurement test says so.
- **Verify** on every new macOS release: that the four undocumented functions are still there. An ordinary test looks them up, without calling them, and fails when one is gone. And whether the documented client gives temperatures by then (§2): if it does, one undocumented function goes.
- **Verify** the battery's and the SSD's figures against something that measures them. Nothing on this project has.
