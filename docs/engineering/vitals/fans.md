# Fan source

Ticket M1-07, requirement VIT-6 in [`PRD.md`](../../product/PRD.md). The code is in [`Packages/SightVitals/Sources/SightVitals/Fans/`](../../../Packages/SightVitals/Sources/SightVitals/Fans/), the tests in `Packages/SightVitals/Tests/SightVitalsTests/Fans/`. The source plugs into the sampler framework of [`architecture.md`](../architecture.md) §6. It is in the app's list of sources ([README.md](README.md)).

**`FanSource`**, id `fans`, reads how fast each of the Mac's fans turns. No documented interface gives that. It comes from the System Management Controller (SMC), **an undocumented interface**, which decision #42 (group C) in [`../../decisions.md`](../../decisions.md) allows, after spike S2 ([`../spikes/S2-sensors.md`](../spikes/S2-sensors.md) §4.3): four patterns of key, read and never written.

**The source sets nothing.** The controller can also be told how fast to turn the fans. No code in this project does that, and §2 says what makes sure of it. Fan control (VIT-11) would be a separate decision.

Everything here was seen on one Mac, but for §4.1, which says what a Mac with no fan answered. **Verify** marks what was not tested.

## 1. Metric and facts

| Name | Unit | Meaning | From |
|---|---|---|---|
| `fans.speed`, one for each fan by its number from 0 | revolutions per minute | How fast the fan turns now | `F0Ac`, `F1Ac` and so on |

The facts (`FanFacts`) list the fans by the same numbers, each with its minimum (`F0Mn`) and maximum (`F0Mx`).

- **Zero is a reading.** The fans of a cool Mac stop, and their speed is then 0. In S2 they started about 95 seconds into a full load. A sentence for this should say that the fans are off, not that something is missing.
- **The minimum is not a floor for the speed.** A fan that has stopped, or is just starting, turns more slowly.
- **Which fan is where is not known.** The numbers do not say left or right, so no label may.
- **The fans are read all the time the sampler runs, whether or not anyone looks:** every second while watched and every five seconds otherwise, the standard rule. The history (VIT-8) needs them with nobody looking, S2 lists fans among what is read always (§6 there), decision #42 sets no condition on when they are read, and a read costs little (§5). Temperatures are different ([temperature.md](temperature.md) §4).
- **The connection to the controller is open for as long as the sampler runs**, from the start of the run and with nobody looking. When the run ends the source closes it (`letGo()`), and the next run opens another.

## 2. What is read, and what makes sure of it

| Asked for | Value |
|---|---|
| The driver of class `AppleSMC` | Found in the I/O registry and opened. None of its registry keys is read |
| Its method 2, with a block of 80 bytes | The one way it is called. The block holds a command, a key and the size of the key's value, and is zero everywhere else |
| Command 9 | How a key's value is laid out: its type and size. Asked once for each key on a connection |
| Command 5 | A key's value |
| The key `FNum` | How many fans the Mac has |
| `FnAc`, `FnMn`, `FnMx`, with a fan's number for n | Its speed, its minimum, its maximum |

Opening a driver and calling a method of it are documented (`IOKit/IOKitLib.h`). The method's number, the layout of the block, the commands and the keys are not. They are the ones S2 used.

**The same method also writes, so two things stand between the code and a write.**

- **Every block is checked as it is sent.** There are 62 questions: the layout and the value of each of 31 keys, which are the number of fans and three keys for each of ten fans. `SMCConnection` compares each block, byte for byte, with those, just before the call. A block that is not one of them is not sent, however it was made: with another command, another key, or anything added to it. The read then fails.
- **The types make nothing else.** What is sent is a type of its own, `SMCBlock`, which only its own file makes, in two ways, one for each command. A key is a type of its own too, `FanKey`, with the fixed list of 31. The compiler refuses code in another file that makes a block or a key of its own. It does not refuse a cast (`unsafeBitCast`), which is why there is a check.

The check covers what goes through `SMCConnection`. Code that opened or called the driver by itself would go around it, and only the tests and the import check below stand against that, before a change is merged.

**What the tests hold the source to:**

- `FanSourceTests` runs the source through its whole life on a made-up controller that notes the class opened and every byte sent. It meets every key missing, zero, slow as when a fan starts, too low, too high, of another type or size, cut short and refused, and the driver gone and back. Any command but the two, any other key, and any byte where zero belongs fails it. It cannot meet every state there is, so code that sent something else only in one of the others would pass it.
- `SMCConnectionTests` sends blocks with each of the other 254 commands, with other keys, with one byte changed and of another length, on no connection at all, and fails unless each is refused before the call. It compares every block the types can make with one written out by hand. It also reads the code: it fails if another file opens or calls the driver, if anything but this source is handed the connection, or if the file that makes the calls holds a name of a driver or a key.
- `PinnedCodeTests` compares the three files that make the calls, the blocks and the keys, line for line, with a copy kept in the tests. Any change fails until the copy is changed too, where a reviewer sees both.
- `Scripts/check-imports.swift` lists the six IOKit functions that `SMCConnection.swift` may use and refuses all others there, and any connection to a driver in any other file.

These read the sources of the `SightVitals` target and nothing else, as [gpu.md](gpu.md) §2 says. **What none of them can see** is what the driver does with a question. S2 used the two commands to read and saw nothing change by them; no document says that they only read.

## 3. Which figures are believed

| Figure | Believed | Otherwise |
|---|---|---|
| Number of fans | 0 to 10, the most the keys can name | Not known, as if the key were missing |
| Speed | 0 to 10,000 rpm | Unknown, never cut to fit |
| Minimum and maximum | Above 0, up to 10,000 rpm | Unknown. Both are when the minimum is above the maximum |

- **The type must be the one S2 saw:** one byte for the number of fans (`ui8 `), a 32-bit floating point number for the rest (`flt `). A key of another type may mean something else, so it counts as missing.
- **The upper bound is this project's own.** The fans of the Mac S2 used turn at up to 7,826 rpm.
- **A wrong figure that is still possible passes.** Nothing compares a speed with the one before it.

**Do the figures mean what their names say?** Nothing macOS ships shows a fan's speed to compare with. What there is: in S2 the fans went from 0 to just above their minimum under load, and in the measurement test (§5), on a very busy Mac, both fans turned within their limits in every one of ten reads.

## 4. When the fans are not there

| What a look finds | What the source does |
|---|---|
| Fans, one of which at least gives its speed | Covers `fans.speed`. A fan that gives none is unknown beside the others |
| That the Mac has no fans | Looks twice more, a quarter of a second apart. If each says so, the source is unavailable as `hardwareAbsent` |
| No driver, a refusal, no number of fans, or fans that give no speed | Looks twice more in the same way, then reports `interfaceMissing` |
| Either, after a request in this run has found fans | The last answer stands and the reads leave gaps, until the fans are back or the run ends. Fans do not leave, so one bad look proves nothing (decision #30 d) |

- **Unavailable for either reason, the source is asked again every minute**, as every unavailable source is. So one wrong answer, "no fans" included, stands for about a minute.
- **A discarded refresh** clears the fan count needed for the next read. If the published table still says fans are available, the sampler queues a fresh lookup, at most once a minute. Without an available table the usual minute check applies.
- **A read in which a call is refused** is a failed read. The connection is closed, and the next read opens another.
- **A read in which no fan gives a speed** is a failed read too, on the same connection.
- The log says once why there are no fan speeds, with macOS's status number and nothing else.

### 4.1 A Mac with no fan

S2 expected `FNum` to be there and to say 0 on such a Mac. **On the one that was asked, a laptop with an M1 and no fan (29 December 2026), the key is missing.** So there are two answers, and they are not the same one:

| `FNum` | What the source reports | What System says |
|---|---|---|
| There, and 0, three times | `hardwareAbsent`: this Mac has no fans | Nothing of fans: no row, no sentence, never "off" |
| Missing, or not a number of fans that can be | `interfaceMissing`: the speed cannot be read here | "This Mac doesn't report fan speed. Temperatures still work." |

**A missing key does not say that there is no fan.** It would look the same on a Mac with fans after a macOS update had taken the key away, so Sight cannot tell the two apart and does not claim the first. The sentence is true of both. Nothing guesses from the kind of Mac either.

## 5. Cost

Measured on 23 December 2026, in one run, on one Mac with Apple silicon, two fans and macOS 27.2.1, release build, while the Mac was very busy with other builds (a load average of about 127):

| Path | CPU | Wall time | Share of one core at 1 s | at 5 s |
|---|---|---|---|---|
| One read a second, as the sampler makes them | 0.11 ms | 0.51 ms, 1.12 ms at worst | 0.011% | 0.002% |
| A new connection, the number of fans and their speeds | 0.19 ms | 0.74 ms | — | — |
| The limits of both fans | 0.08 ms | 0.65 ms | — | — |

The check of each block (§2) is in these figures. One run without it, on the same day, gave the same CPU time to within 0.01 ms. S2 measured 0.21 ms, with the number of fans in every read. A read waits on the controller for longer than it computes, so every one runs off Swift's shared pool, on an `OffPoolReader` of the source's own ([README.md](README.md) rule 10).

```
SIGHT_MEASURE=fans swift test -c release -Xswiftc -enable-testing \
  --package-path Packages/SightVitals --filter FanMeasurementTests
```

It is the only test that opens the controller. It prints costs, and whether the fans turn within their limits, never a speed.

## 6. Left out

| Figure | Why it is left out |
|---|---|
| The speed a fan is told to reach (`FnTg`) | Not in decision #42, and no requirement asks for it |
| Fan control | A separate decision (VIT-11). It would write to the controller |
| The SMC's temperature, power, voltage and current keys | Their meanings are not published, and decision #42 (E) shows no value whose meaning is not |

## 7. **Verify** items

- **Verify** on another Mac with no fan, and on a desktop without one: which of the two answers of §4.1 it gives. One such Mac was asked, and its key is missing.
- **Verify** on every new chip and macOS release: that the keys are there with the same types. The measurement test fails with a sentence that says so when they are not.
- **Seen in the signed app** with the hardened runtime, on 29 December 2026, on a Mac with two fans: the driver opens, and macOS asks the person for nothing. It opens when the sampler starts, so a prompt would come at launch, with nobody looking at the fans. **Verify** both again on every new macOS release. An app in the App Sandbox is generally not allowed to open it (S2 §5); this one is not sandboxed.
- **Verify** on a quiet Mac: that the fans read 0 when they are stopped and nothing can be heard, and that they start under a load of a few minutes.
