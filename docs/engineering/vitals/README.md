# Vitals sources

Each source in `Packages/SightVitals` reads one part of the Mac through the sampler framework (`../architecture.md` §6). This folder holds one notes file per source: what it reads and through which interface, how its figures were compared with the system's own tools, what a read costs, what it leaves out, and what is still to verify.

| Source id | Ticket | Reads | Notes |
|---|---|---|---|
| `cpu` | M1-02 | Usage in total and per core, split into user and system; load averages | [cpu.md](cpu.md) |
| `memory` | M1-03 | Used, app, wired, compressed, cached, free, swap, pressure | [memory.md](memory.md) |
| `network` | M1-04 | Bytes and rates per interface and in total; connectivity | [network.md](network.md) |
| `disk.space`, `disk.io` | M1-05 | Space per volume; read and write rates per drive and in total | [disk.md](disk.md) |
| `battery`, `power` | M1-06, M1-07 | The internal battery, with its cycles and maximum capacity; power supply, the power the Mac draws, the adapter's rating, Low Power Mode, a UPS | [battery.md](battery.md) |
| `gpu` | M1-07 | How busy the GPU is, and the memory it is using | [gpu.md](gpu.md) |
| `thermal` | M1-07 | The Mac's thermal level: a state, not a temperature | [thermal.md](thermal.md) |
| `temperature` | M1-07 | Temperatures of the battery, the SSD, and a set of numbered sensors whose place is not known | [temperature.md](temperature.md) |
| `fans` | M1-07 | The speed of each fan, and the limits it turns within | [fans.md](fans.md) |
| `component.power` | M1-07 | The power that the processor, the Neural Engine and the memory use | [component-power.md](component-power.md) |
| — (`ProcessSampler`) | M1-08 | CPU, memory, disk and energy of each of the person's own processes, grouped by app; not a source (decision #28) | [processes.md](processes.md) |

**The app reads all of them** (`VitalsWiring.liveSources()`). `gpu`, `temperature`, `fans` and `component.power` are shown by System's Sensors and GPU panels ([views.md](../views.md) §9 and §11); `thermal` is read and recorded, and no screen draws it yet. `temperature` and `component.power` are read only while System shows them, so history has nothing of them from any other time.

Demo mode serves the metrics of the sources the app reads from fixtures, and no others: its table for each source is the live table on an Apple silicon laptop on battery, and a test compares the two (`../architecture.md` §15.1). A ticket that adds or removes a metric of a source changes demo mode too.

## Rules every source follows

These were settled when the first five sources were reviewed together (`../../decisions.md` #28 and #30). A new source follows them, and a review checks them.

**Names and values**

1. A metric name is lowercase words joined by dots and starts with its source's id: `disk.io.drive.read.rate`.
2. A name carries no unit. A byte counter is the bare name (`network.received`), its rate adds `.rate`, and a part of a whole adds `.share` (`memory.used.share`).
3. A value is a `Double` in a base unit: bytes, bytes per second, seconds, watts, volts, amperes, degrees Celsius. A fan's speed is in revolutions per minute, the unit everyone gives it in. A share runs from 0 to 1. A state is a small whole number with a Swift enum beside it.
4. A metric that is one minus another is not stored. CPU idle is 1 minus usage.

**Unknown, missing and failed**

5. A metric the source covers is in every reading. When it has no value now (time to empty while charging), it is unknown, not left out, so a chart breaks instead of drawing across.
6. A rate comes from a counter and the read context's `continuousElapsed`. It is unknown on the first read, after anything came between two reads, and when the counter went backwards. A counter that went backwards starts a new history; no wrap is assumed.
7. A total made from several counters is unknown for a read in which any of them is new, gone or went backwards. A missing reading is never a zero.
8. A source is unavailable as "interface missing" only when the interface truly is missing. One failed read, at launch or later, is a failed read, and the source stays available.

**Reading**

9. Documented interfaces only: a public header or Apple documentation. Anything else is listed under "needs a decision" in the source's notes and stays out of the code until the project decides (see below). What a decision allows is read key by key, and a test records every key asked for and fails on any other ([battery.md](battery.md) §2, [gpu.md](gpu.md) §2). A new reader of the I/O registry goes through `DeviceRegistry`, which names nothing itself. The reader takes it as a finder and never calls it by name, so a test's stand-in for the finder sees everything the source asks for; `DeviceRegistryTests` reads the code and fails on any mention of `DeviceRegistry` but the lines that hand it over. `Scripts/check-imports.swift` holds the sources to that: it refuses any IOKit function outside `DeviceRegistry.swift`, except the documented power sources interface and the calls the reader of drives needs, and in that file a copy of a whole entry, a write, or anything else but its four calls. It holds the HID event system the same way to `Temperature/HIDEventSystem.swift` and the eight functions that read a temperature ([temperature.md](temperature.md) §2), and the library of energy counters to `ComponentPower/ReportLibrary.swift` and seven functions ([component-power.md](component-power.md) §2). No file but those two may load a C function by its name. Only `Fans/SMCConnection.swift` may connect to a driver, and only the fan source uses it; the driver can also be written to, so that file compares each block with the project's questions and sends no other ([fans.md](fans.md) §2). Neither check sees every way a call can be written, so `PinnedCodeTests` compares the code of `DeviceRegistry.swift` and of those three files, and of the two that say what is asked of the fans' driver, line for line, with a copy kept in the tests: a change to any is made in both places, and is reviewed against decision #42.
10. A read that can block runs off Swift's shared pool, answers a cancelled caller at once, and never lets a stuck call hold more than one thread. The framework's `OffPoolReader` gives all three, and every such read goes through one: `disk.space`; `battery` and `power`, which share one; `temperature`; `fans`; `component.power`; and the network source's request to System Configuration ([disk.md](disk.md) §3). Sources that ask the same service share a reader. A source that starts a request outside the sampler's schedule gives it a limit of its own, counted in the sampler's time ([network.md](network.md) §3).
11. A source is a reader plus pure functions. The pure functions are tested on fixtures. Tests against the live system assert only what holds on every Mac, because continuous integration runs on a virtual Mac. Comparisons with system tools and cost measurements run only when asked for (`SIGHT_MEASURE`).

**Privacy**

12. Names the system reports (a volume, an interface, a UPS) are observed data: they are carried as observed strings and print redacted. Addresses are facts kept apart from metrics, and print redacted too.
13. Nothing that identifies the Mac a figure was measured on goes into fixtures, notes or commit messages: no serial numbers, UUIDs, addresses, or host, user, volume or network names. Figures are given as shares where an absolute figure would say more than it needs to.

**Coverage that changes while running**

14. A source reports its coverage when it is asked, and holds its readings to the table it last reported: a key that appears later is left out until the source has been asked again. A source whose coverage can change keeps the `SourceRequests` the sampler hands it in `connect(_:)` and calls `capabilitiesChanged()` when a read shows more than its table (`../architecture.md` §6.1). It declares `connect(_:)` as `async`. The sampler drops any reading the applied table does not allow, but a source does not lean on that: its own tests still run its readings through `contradictions(in:)`.
15. What a single look cannot settle is left to the reads. The sampler asks a source whose last read failed for its capabilities every minute, so `capabilities()` must not conclude from one odd look what `sample(context:)` would count as one failed read: no battery in one snapshot once a battery was seen, or no power source information at all once a request in this run has looked and found the source available ([battery.md](battery.md) §1). A look may also take its time: `component.power` cannot tell from one report whether a counter counts, so the first look of a run waits, four and a half seconds at the most, until the counters move ([component-power.md](component-power.md) §5). A run begins for a source when the sampler connects it.

## Left out until a decision

Decision #42 (`../../decisions.md`) allows four undocumented, read-only interfaces for sensors (spike S2, report §7, A to D). Of the first, the battery's registry entry and the GPU's statistics are read; of the second, the temperatures of sensors named by part; of the third, the speed and the limits of the fans; of the fourth, the power of the processor, the Neural Engine and the memory. What the decision allows and no source reads yet, and what it does not cover, is not read, and the screens that would show it show nothing:

| What | Why no documented interface gives it | Notes |
|---|---|---|
| CPU usage by kind of core | The documented `sysctl` names give how many cores of each kind, not which core is which | [cpu.md](cpu.md) |
| Memory pressure at launch | The documented pressure source reports changes only, so pressure is unknown until it first changes | [memory.md](memory.md) |
| Battery condition, on Macs whose battery does not publish it | Neither the documented keys nor the registry keys looked at give it there | [battery.md](battery.md) §8 |
| Bluetooth accessory batteries | The documented power-source list does not include them | [battery.md](battery.md) |
| Disk health | The NVMe S.M.A.R.T. header ships in the SDK but has no documentation page, and needs a small C module target | [disk.md](disk.md) |
| Temperatures of the processor, of the GPU, of the enclosure, or of one core | Spike S2: no sensor is named for them | [temperature.md](temperature.md) §6 |
| GPU time per process, the GPU's power | Spike S2 | [gpu.md](gpu.md) §6 |

## Where the screens depart from the frames

The frames were drawn before the sensors were read. Where a frame shows a figure no source can give, or a name no source knows, the screen shows what is known. Each of these is one place in the code, so a different choice is a small change. The words are in `SystemText+Sensors.swift` (`Packages/SightUI`).

| Frame | What it draws | What the screen shows | Why |
|---|---|---|---|
| B16; and A7f, B1, B2 and C6 when they are built | "CPU temperature", "CPU 58 °C" | "58 °C", "hottest": the hottest of the sensors Sight can read (`temperature.hottest`) | No sensor is named for the processor, and macOS does not say where the numbered ones sit. "The hottest sensor" is true wherever they are ([temperature.md](temperature.md) §1) |
| B16, A7f | Temperatures of the GPU, the enclosure and the CPU's performance cores | No row and no dash. The rows are SSD, Battery and Other sensors | No source can fill them, and a dash would promise a figure that never comes |
| A7f | "Left" and "Right" fans | "Fan 1" and "Fan 2", from 4×; "Fan" on a Mac with one | A fan has a number, and nothing says which side it is on ([fans.md](fans.md)) |
| The sample data | Fans at 1,450 rpm | Fans at 2,350 rpm | On the one Mac measured a fan turns at about 2,300 or more, or not at all, so 1,450 is a speed it only passes through |
| B16 | No power of the chip's parts, which A7f draws | Three rows in the Sensors panel from 4×: Processor, Memory, Neural Engine, each an average over up to 30 seconds that says how long it covers so far ("over 5 seconds" at first) | Nothing opens A7f yet, and System at 4× is the place for figures of parts. The average is there because one figure can lie a quarter off ([component-power.md](component-power.md) §4). A Mac that gives no power of a part has no row for it, and an M1 laptop gave none at all (§1.1 there) |
| B16 at 4× in the first window | Every panel and the table in one view | With two fans the Sensors panel has eight rows, so the view scrolls to the table. At 1× it does not | The fans' and the powers' five rows are figures of parts, which belong at 4×, and none of them is worth leaving out for the table ([views.md](../views.md) §9) |
| B16 over 24 hours and longer | A temperature line over the whole range | A line only for the times System was on screen, and under it "Read only while on screen." | The temperatures are read only while someone looks (rule 18). Whether to read them once a minute at other times is a later decision |
| B16 | The GPU's three top apps: Xcode 6%, Safari 3%, Cursor 2% | The GPU's use and its line, and no list of apps | No source reads the GPU's time per app |

**What is read when.** "Read only while on screen." stands under the temperatures' line and is true of the temperatures, and of the power of the chip's parts, which is read from 4× only. It is not true of the GPU's use, the fans' speed and the thermal state: they are read every five seconds with no window open too, for the history ([gpu.md](gpu.md), [fans.md](fans.md), [thermal.md](thermal.md)). The thermal state is not drawn yet.

## What the platform does that the headers do not say

Measured while building the sources, on macOS 27.2 and Apple silicon. Each is a **Verify** item on a new macOS release.

- **`host_statistics64` answers from a cache when it is called often, and the cache is shared by every process.** Another program that polls it can make memory figures up to about a second old. `host_processor_info` is not cached. ([memory.md](memory.md), [cpu.md](cpu.md))
- **The route `sysctl` (`NET_RT_IFLIST2`) and `getifaddrs` give an ordinary process coarse byte counters:** wrapped at 32 bits and rounded down to 1 KiB. The interface MIB (`ifmib(4)`) gives the full counters. ([network.md](network.md), decision #29)
- **A CPU idle tick counter can step backwards without a reset.** It is rare (seen only in back-to-back reads, never at one read a second), and a step can be as large as a hundred ticks. ([cpu.md](cpu.md))
- **Listing volumes with `mountedVolumeURLs` and `.skipHiddenVolumes` reads each browseable volume's root,** so it can wait on a dead network share. The kernel's mount table (`getfsstat` with `MNT_NOWAIT`) does not. ([disk.md](disk.md))
- **System tools need care as a yardstick.** `top` takes over a second for its first sample, so a comparison follows the tool's own lines, not a clock; `iostat`'s "MB" is 1,048,576 bytes. ([cpu.md](cpu.md), [disk.md](disk.md))
- **An ordinary process may measure only its own account's processes.** For root's and the system accounts', `proc_pid_rusage` and `proc_pidinfo` (task and full process info) refuse with `EPERM`; the short process info and `proc_pidpath` still answer. On a quiet Mac those processes held about half of the CPU in use, including `kernel_task`, `WindowServer` and `fseventsd`. ([processes.md](processes.md))
- **`proc_pid_rusage` gives CPU times in Mach time units**, 125/3 ns each on Apple silicon; the header gives no unit. Its disk write counter counts a write when the process makes it, its read counter only reads that reach storage. ([processes.md](processes.md))
- **`top`'s second sample covers less time than it reports**: a busy loop read 85.8% there and 99.6% from the third sample on. A comparison with `top` uses its third sample. ([processes.md](processes.md))
- **The CPU tick counters fall short of the wall clock.** Summed over every core, `host_processor_info`'s ticks were fewer than 100 a second a core in every 2-second interval measured: by up to 0.006 of a core a core on a quiet Mac and 0.017 under a load that switched every 10 ms. Why is not known. A figure that compares ticks with an exact time reads low by that much. ([processes.md](processes.md) §4.3)

**Events**

16. A source that watches a system notification turns it into a request and does nothing else: its handler calls `readSoon()` or `capabilitiesChanged()` through the run's requests (`WatcherRequests`), or `readSoonWithFacts()` for an event that may change the facts too, which leaves the read and the facts in one note that the sampler takes whole, and reads nothing, logs no observed text and allocates nothing that grows. The watcher lives as long as its source and its registrations end when it goes. Tests make and drop sources or watchers many times and check what is left: no registration with a stand-in for the power source notifications, no memory pressure source that is not cancelled, no watch with a stand-in for DiskArbitration, and no network source's readers or path watcher still held, the path watchers with the system's monitor running in them. No ordinary test checks that a path watcher cancels its monitor when it goes, since the monitor shows nothing a test can read, or that a DiskArbitration session unregisters its callbacks, since no ordinary test opens one ([disk.md](disk.md) §9). Only documented notifications are watched ([battery.md](battery.md) §2, [memory.md](memory.md) §3.3, [network.md](network.md) §2, [disk.md](disk.md) §9).

**Facts**

17. A source's facts are one type that conforms to `VitalsFacts`, given from `readFacts()` declared with exactly the protocol's signature: one that returns the source's own type instead does not meet the requirement, and the default, no facts, is used. A test reads every source's facts through the protocol. A facts read that can block goes through `OffPoolReader`, as a read does. A source says `factsChanged()` when what its reads already see shows a change, or when an event it watches may have changed them (rule 16), and the sampler publishes only a real change. A read compares what it sees with what the source's last read or facts read saw, so a change that a facts read has already brought in is not said again, and costs no second facts read. Each list of facts is kept in an order its type states, so the same list in another order is no change. Facts are observed text and addresses: never logged as public, never put into a path, a pattern or a command, and in fixtures and notes made up (`../architecture.md` §6.4).

**Sources used only while watched**

18. A source whose reads cost the hardware something, or whose first use might make macOS ask the person for a permission, says that it is used only while watched (`isUsedOnlyWhileWatched`). The sampler then makes no call on it, not even `connect(_:)`, until someone looks at one of its figures: not at launch, not after a wake, not at the minute, not for a refresh. Ten seconds after the watching stops (`VitalsSampler.letGoDelay`), and at the end of a run, it calls `letGo()`, and the source drops what it holds of the system's. A view that closes and opens again sooner costs nothing anew. One that opens later finds a fixed order: the source has let go, it is asked, it has answered, and only then is it read, for its figures or its facts. An answer from before it let go is void, however late it comes. A call from before can still be under way while `letGo()` runs, so the source drops what such a call opens, as `temperature` and `component.power` do with a look. The same goes for a read from before that ends late by throwing `.unavailable`: it leaves its gap and changes nothing else, so the answer to a new request stands. Both sources of this kind throw only `.readFailed` from a read, since a new look shows better whether something is gone. Such a source has no reading and no gap for the time nobody looks, and until it is first watched its capabilities are not known, which is not the same as unavailable. There are two: `temperature` ([temperature.md](temperature.md) §4) and `component.power` ([component-power.md](component-power.md) §5). `VitalsSamplerRestingTests`, `VitalsSamplerUnwatchedTests` and, for the order, `VitalsSamplerLettingGoTests` hold the sampler to this. A source of this kind has two tests of its own: that whole runs with nobody watching ask the system for nothing, and, comparing the code of its initializers with a copy, that making it asks for nothing either. Which sources are read always and which only while watched, and why, is in `../architecture.md` §6.3.

**What a source holds open**

19. At the end of a run the sampler calls `letGo()` on every source the run used, of either kind. A source that holds something open in the system from one read to the next closes it there, and declares the method `async`: `fans` closes its connection to the controller. The default does nothing. Watchers of system events are not part of this: they live as long as their source (rule 16).

## To verify on the test Mac

- **Waking from sleep is seen as a late wakeup** (M1-20). After a wakeup that comes more than five seconds late, the sampler asks every source again what it can tell (`../architecture.md` §6.2). The reasoning is that the app's clock, `ContinuousClock`, keeps counting while the Mac sleeps, so the wakeup that fell due during the sleep arrives late by about the length of the sleep. This is tested on a manual clock only: the Mac the sampler was built on is never put to sleep. **Verify** by letting the test Mac sleep for a minute while Sight runs: the vitals log should carry one line saying how late the wakeup came and that every source is asked, each source should have a `notRunning` gap over the sleep, and a source whose answer is different after the sleep should publish new capabilities without a restart. Keep a source other than battery and power being read, so the sampler's planned wakeup is seconds away rather than a minute (`../architecture.md` §6.2 says why). A sleep shorter than five seconds should log nothing.
- **A plug or unplug is read within a second** (M1-20): the power source notifications fire as the header says. Steps and what to watch are in [battery.md](battery.md) §9.
- **A change of network or of volumes is read within a second** (M1-21). The network source asks for a read and its facts when the path monitor reports a change of path ([network.md](network.md) §2), and `disk.space` when DiskArbitration reports a disk or a volume event ([disk.md](disk.md) §9). Tests call the handlers themselves, through stand-ins: the system's path monitor runs in two of them without its answers being looked at, no ordinary test opens a DiskArbitration session, and the measurement in `../architecture.md` §6.5 changes nothing on the Mac. **Verify** on the test Mac with `SIGHT_MEASURE=events-check swift test --package-path Packages/SightVitals --filter EventsCheckTests`, which runs both sources in a sampler for three minutes with nobody watching, so network is read every five seconds and disk space every minute, and prints each read and each change of facts with its second and a count, never a name. A read between the slots, within about a second of each change, means the event came through:
  - V1. Wi-Fi off and on, a cable plugged and unplugged, a VPN connected and disconnected: a `network` read at the next whole second for each.
  - V2. An interface that comes or goes outside the path (a virtual machine started with a bridged adapter, a USB adapter with no cable): is there a read between the slots? If not, the change is found at the next slot, as before M1-21.
  - V3. An address that changes on an interface that stays (a new DHCP lease, an IPv6 address that rotates): is there a `network` facts change within the second? If not, the address is found at the next facts read, within a minute (network.md §2). For V2 and V3 the project decides then whether a System Configuration watcher (`SCDynamicStore.h`) is worth adding; nothing changes before.
  - V4. A disk image and a USB volume mounted, renamed and ejected: a `disk.space` read and a facts change within a second for each. A rename shows only if the change of a volume's name is reported, as the header says.
  - V5. A network share mounted and unmounted: does any callback come? It is listed but never read (disk.md §3), so only its facts line would show.
  - V6. Thirty disk images mounted at once, and Wi-Fi turned off and on several times in a row: at most one read and one facts change a second for each source.
  - V7. The app left alone for ten minutes, built with M1-21 and from the commit before it: the same wakeups, within noise. The measurement in `../architecture.md` §6.5 checks this in a test process only.
- **App Nap** (M1-20). Sight is a menu bar app, and nothing in it turns App Nap off, so the system may defer its timers while it has no window on screen. A wakeup deferred by more than five seconds looks to the sampler like a sleep, and each one makes it ask every source again: a cost the measurements in `../architecture.md` §6.5 cannot show, since they ran in a test process, not in the app. **Verify** on a real Mac with the app built: leave it in the menu bar with no window open for ten minutes and count the lines in the vitals log that say a wakeup came late. If there are any, the project decides whether the app should keep App Nap off while it samples, or the rule should change. No code changes before then.
