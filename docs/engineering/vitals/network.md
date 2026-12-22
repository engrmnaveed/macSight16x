# Network source

Ticket M1-04, requirement VIT-4 in [`../../product/PRD.md`](../../product/PRD.md). The code is in `Packages/SightVitals/Sources/SightVitals/Network/`, and the framework it plugs into is in [`../architecture.md`](../architecture.md) §6.

The source reads byte counters the system already keeps, and asks the system's path monitor whether the Mac is connected. It makes no network call of its own.

Measured on 4 December 2026 on one Mac (Apple silicon, macOS 27.2.1, 29 network interfaces), from an ordinary test process: no `sudo`, no entitlement, nothing installed. Figures are from one machine on one day: treat them as sizes, not constants.

## 1. Metrics

The source id is `network`. Every metric's coverage is `exact`. An interface's instance is its name as the system reports it (`en0`), as an `ObservedString`.

**The totals are the bytes crossing this Mac's own Wi-Fi, wired and cellular ports** (§3). With that definition they are exact sums of exact counters, not estimates of the Mac's traffic.

| Metric | Unit | Instance | Meaning |
|---|---|---|---|
| `network.interface.received` | bytes (a count) | interface | Bytes the interface has received since it was attached, usually since the Mac started |
| `network.interface.sent` | bytes (a count) | interface | Bytes it has sent since it was attached |
| `network.interface.received.rate` | bytes per second | interface | Bytes received since the previous read, per second |
| `network.interface.sent.rate` | bytes per second | interface | Bytes sent since the previous read, per second |
| `network.received` | bytes (a count) | none | `network.interface.received` summed over the interfaces the totals count (§3) |
| `network.sent` | bytes (a count) | none | The same for bytes sent |
| `network.received.rate` | bytes per second | none | The received rates summed over the counted interfaces |
| `network.sent.rate` | bytes per second | none | The same for bytes sent |
| `network.connectivity` | state, `NetworkConnectivity` | none | 0 not connected, 1 needs a connection to be set up (as a VPN on demand), 2 connected |
| `network.connectivity.expensive` | state, `NetworkPathFlag` | none | 1 when the system treats the path as expensive (cellular, a personal hotspot), else 0 |
| `network.connectivity.constrained` | state, `NetworkPathFlag` | none | 1 when the path is constrained (Low Data Mode), else 0 |

**When a reading is unknown** (`.unknown(.notReported)`, never a zero):

- An interface's rate, on the first read, after a hole (the context's `continuousElapsed` is `nil`, or not positive), when the previous read did not have an interface of that name, or when its counter went backwards. A counter that went backwards means the interface was reset, or a new interface took the name: that read starts a new history. No wrap at 2^32 or any other size is assumed and repaired. One reset cannot be seen: a new interface that takes an old name with a counter already above the old one's. That read's rate is the new counter minus the old one. The new counter started from zero during the interval, so the figure is lower than the traffic in that interval: an underestimate, never a spike.
- A total counter, on the source's very first read, when there is nothing to compare it with; on the read after one whose counted set was unknown; and on a read in which a counted interface is new or gone or its counter went backwards, so that a total never jumps (rule 7 in [README.md](README.md)). The next read goes on from the new sum. Across a sampler restart, a hole or a failed read, the total counters stay known when the counted interfaces are the same and none of their counters went backwards: a sum of counters does not depend on the time between reads.
- A total rate, when any counted interface's rate is unknown, or when the set of counted interfaces changed since the previous read (one appeared or went away), since the traffic of an interface that went away between two reads is lost.
- All four totals, before System Configuration's first usable answer, and while a new interface whose link type may be a port's has no answer (§3). A read never waits for System Configuration: it asks beside the read, so after such an interface appears the totals are unknown for that read and the next. An answer that is no use leaves the last good one in place, so totals that were known stay known. A new interface whose link type is presumed other (a VPN's tunnel, a bridge) does not hold the totals.
- The path's three readings, before the monitor's first answer. Expensive and constrained are known only while connected.

Interfaces come and go: a read has readings only for the interfaces present. Interfaces are known by name only; the system reuses interface indexes as tunnels and bridges come and go.

**Facts read on request**, not metrics: `NetworkSource.interfaces()` returns a `NetworkInterfaceFacts` for each interface present, with its name, its kind (Wi-Fi, wired, cellular or other; unknown for a new interface whose link type may be a port's, until System Configuration answers about it), whether it is up (`IFF_UP`), and the IPv4 and IPv6 addresses assigned to it. These are the Mac's own addresses on its networks, not the public address the internet sees. They are private data: each is a `NetworkAddress`, which prints and dumps as a placeholder; they are never logged in the clear, and never in fixtures or notes. Since M1-20 the sampler keeps them as `NetworkFacts` (`VitalsProvider.facts(_:)`), with the interfaces in the order of their names' text and each one's addresses in the order of theirs, whatever order the system listed them in. The source says they changed when a read lists a different set of interfaces or finds one gone up or down (`IFF_UP`, which every read already sees), when System Configuration answers about their kinds, and, since M1-21, whenever the network path changes (§2). A read compares with what the last read or facts read found, so a change that a facts read has already listed is no change at the next read. No read sees an address, so a change of address on an interface that stays is caught only if the path changes with it: that is a hypothesis to **Verify** (§2), not something the header promises.

## 2. Where each figure comes from

| Figure | Interface | Documentation |
|---|---|---|
| Byte counters, name, flags, link type | The interface MIB sysctl: `net.link.generic.system.ifcount` for the last row, then each row's `IFDATA_GENERAL` column (`CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, row, IFDATA_GENERAL`), an `ifmibdata` holding the name, flags and an `if_data64` with `ifi_ibytes`, `ifi_obytes` and `ifi_type` | `ifmib(4)`, `net/if_mib.h`, `net/if_var.h`, `net/if_types.h` |
| Rates | Change of a counter divided by `SampleContext.continuousElapsed` | architecture §6.1 |
| Kind of interface | `SCNetworkInterfaceCopyAll`, `SCNetworkInterfaceGetBSDName`, `SCNetworkInterfaceGetInterfaceType`; plus `IFT_CELLULAR` from the MIB | `SystemConfiguration/SCNetworkConfiguration.h` |
| Connectivity | `NWPathMonitor`: `status`, `isExpensive`, `isConstrained` | Network framework |
| Addresses | `getifaddrs` | `getifaddrs(3)` |

How the MIB is read, as `ifmib(4)` describes: rows 1 to the last row, one sysctl each. The table can have holes; a row that answers `ENOENT` (or fails any other way) is skipped for that read and does not fail the whole read. The buffer has room for twice an `ifmibdata`. An answer shorter than one `ifmibdata` is skipped, so nothing is read past what the system wrote; a longer one is read up to the end of the structure this code knows, so a later macOS that adds fields does not make the source unavailable. A name must end within its field and not be empty. Each row carries its own name, so nothing can change between listing an interface and reading it. If the MIB is not there at all, or answers for no interface (every Mac has a loopback interface), the source reports `.unavailable(.interfaceMissing)`.

The path monitor reports by callback, on a queue of its own, "with the current path when start is called and any time the path changes" (`Network/path_monitor.h`); the source keeps its latest answer and returns it when read. It sends no traffic: while a process ran the monitor, `lsof -i` listed no internet socket for it.

**When the path changes** (M1-21), the watcher's handler stores the path's state and asks the sampler for a read at the next whole second and for the facts, in one note (`readSoonWithFacts()`), through the run's requests (`WatcherRequests`, rule 16 in [README.md](README.md)), and does nothing else. So an interface that joins or leaves the path, or a change of connectivity, is read at the next whole second rather than at the source's slot, which is up to five seconds away when nobody watches network. The sampler takes the read and the facts together, and reads the facts in the pass that takes the note: at once, unless it has already looked for notes or read this source's facts in that second, and then at the next whole second, with the read (`../architecture.md` §6.3). Of the path it keeps the status and the expensive and constrained flags; the path's interfaces and gateways are never read. The monitor runs from when the source is made until it goes: the watcher cancels it then, and its handler holds only the state it writes and the requests, never the watcher, so nothing keeps the watcher alive. `path_monitor.h` allows one more call after the cancel, until the cancel has completed; it writes to that state and asks through requests whose run has ended, and so does nothing. The answer at start comes before the sampler connects the source, or just after, which costs at most one extra read and one facts read for the source's life. A storm of changes, such as a flapping Wi-Fi link, is read at most once a second, with the facts read at most once a second, and wakes the sampler at most once a second, or once more in a second for an answer that comes late (`../architecture.md` §6.3). Left alone, the monitor called back once at start and never in the minute after, and cost nothing that could be measured (`../architecture.md` §6.5). It reports no failure: if it never answers, connectivity stays unknown and the source reads on its own slots. Tests call the handler as the monitor would, through readers that stand in for the system's (`NetworkPathWatcherTests`). One also makes the system's readers, as the source made with no arguments does, with a path watcher whose monitor runs, and checks that the requests it hands them reach that watcher's handler; another makes path watchers and lets them go, and checks that each is gone. Neither looks at an answer of the monitor.

**What the header does not promise**, and so is to **Verify** on the test Mac ([README.md](README.md), "To verify"): the path is the system's view of the interfaces "associated with the path", not every interface. An interface that comes or goes outside it (a virtual machine's bridge, an adapter with no link) may change no path and is then found at the source's next slot, as before M1-21. Nothing in `Network/path.h` puts addresses in the path either, so an address that changes on an interface that stays may not change it: the facts then show the new address at their next read for another reason, at the latest when System Configuration is asked again after a minute of sampling (§3) and its answer says the facts may have changed.

On macOS 27.2.1 `getifaddrs` gives link-local IPv6 addresses with their scope in `sin6_scope_id` and the address bytes clean. The source still clears the third and fourth bytes of a link-local address, where BSD network code has by convention put the interface index; in a link-local address they are always zero.

## 3. Which interfaces the totals count

**Rule:** an interface counts toward the totals when it is a network port of kind Wi-Fi, wired or cellular. The kind comes from System Configuration's list of the Mac's network ports (the ones a person can set up in System Settings) and its type for each: `IEEE80211` is Wi-Fi, `Ethernet` is wired, `WWAN` is cellular. An interface whose link type is `IFT_CELLULAR` is cellular whether listed or not. Everything else is "other" and is not counted. `SCNetworkInterfaceCopyAll` reports a failure as an empty or short list, not as nothing; every Mac has at least one Wi-Fi or wired port, so a list that names none is treated as no answer: the last good answer stays, and before the first one the totals are unknown. The rule is by type: names are used only to match an interface in the MIB with its entry in System Configuration.

Counting only ports counts each byte once, on the port that carried it:

| Left out | Why |
|---|---|
| Loopback (`lo0`) | Traffic that never leaves the Mac |
| Tunnels: a VPN's `utun`, IPsec, `gif`, `stf` | Their traffic is carried by a port, which already counts it (with the tunnel's overhead) |
| Bridges (`bridge0`, the Thunderbolt Bridge; `bridge100` for virtual machines), VLANs, bonds | Their traffic passes through member ports or a parent port, which count it |
| Apple's peer-to-peer interfaces (`awdl0`, `llw0`, `nan0`) | AirDrop, Continuity and Wi-Fi Aware traffic between nearby devices, not the Mac's traffic with its networks |
| Virtual machines' interfaces (`vmenet`) | Traffic between the Mac and its virtual machines; what a virtual machine sends out is counted again on the port |
| Packet taps, internal interfaces (`pktap0`, `anpi`), the access point interface (`ap1`) | Not ports System Configuration lists |

On the Mac measured, the counted interfaces were `en0` (Wi-Fi) and `en1` to `en6` (wired ports, some of them members of `bridge0`). System Configuration also listed `bridge0`, as type `Bridge`, which is "other".

**When interfaces come and go.** Every read forgets the interfaces that are no longer present, so a name that comes back is a new interface. System Configuration is asked, beside the read, about every new interface whatever its link type, and its answer wins. Until it answers, a new interface's link type decides whether the totals wait:

- These link types are presumed other, so the totals do not wait: loopback (`IFT_LOOP`); tunnels and encapsulation (`IFT_GIF`, `IFT_STF`, `IFT_FAITH`, `IFT_ENC`); interfaces built from others (`IFT_BRIDGE`, `IFT_L2VLAN`, `IFT_IEEE8023ADLAG`); packet taps and logs (`IFT_PKTAP`, `IFT_PFLOG`, `IFT_PFSYNC`); and `IFT_OTHER`. All but the last are software interfaces by their definition in `net/if_types.h`. `IFT_OTHER` is not: the header defines it as "none of the following". It is on the list because it is what macOS gives VPN tunnels and IPsec, which come and go often, and no port has been seen with it. If a port did report it (a modem, say), it would be left out only until System Configuration answers, normally the next read, and that read's totals would be unknown as it joins them.
- Every other link type may be a port, so the totals are unknown until System Configuration answers: Ethernet, cellular, and any type not on the list above.

On the Mac measured, the tunnels (`utun`) were type 1 (`IFT_OTHER`), the bridges 209 (`IFT_BRIDGE`), and every interface System Configuration listed as Wi-Fi or wired was type 6 (`IFT_ETHER`). So a VPN connecting and disconnecting leaves the totals and their rates known.

**A short answer does not drop a port at once.** If System Configuration's new answer leaves out a port the source knows, and the port's interface is still present, the port keeps its kind through two such answers in a row; a third drops it. A one-off short answer therefore cannot lower totals that read as known, and a lasting change in System Configuration is followed within about three minutes. An answer that names the port as something else is followed at once.

Why not decide by link type or by the kernel's "functional type": the link type (`ifi_type`) is `IFT_ETHER` for Wi-Fi, wired ports, `awdl0`, `llw0`, `ap1` and the virtual machine interfaces alike. The functional type (`SIOCGIFFUNCTIONALTYPE`, `net/if.h`) separates `awdl0` from Wi-Fi but reports `vmenet0`, `vmenet1`, the `anpi` interfaces and the bridges as wired, so it would count virtual machine traffic twice. System Configuration lists none of the virtual machine or `anpi` interfaces, and lists a bridge as type `Bridge`.

**What the rule gets wrong:**

- With Internet Sharing on, forwarded traffic is counted twice: once on the port it came in on and once on the port it left by.
- A VPN's own overhead is included, on the port under the tunnel.
- System Configuration is asked again on the first read of each sampler run, when any new interface appears, and after every 60 seconds of sampling, counted from the sampler's elapsed time (the source keeps no clock). A port that appears in the MIB before System Configuration lists it can be left out of the totals for up to a minute. An adapter replaced by another under the same name between two reads is taken for the same interface: it keeps the old one's kind until an answer says otherwise. If the old one was a port and the answers leave the new one out, it stays counted through two such answers and is dropped at the third.
- The total counters are sums at one moment, not since-boot counts. When a counted interface goes away (a USB adapter unplugged), that read's totals are unknown and the next goes on from the smaller sum. When one appears, the totals are unknown until System Configuration has answered about it and for one read after, normally two reads (§1). Anything that adds up traffic from the totals starts again after such a gap.
- If System Configuration does not answer a request, the source stops waiting for it after ten seconds of sampling (`NetworkSource.kindsPatience`; an answer took 1.4 to 8 ms, §6). The time is the sampler's, added up from the reads, because the source keeps no clock. A request left over from a run that stopped is still under way when the next run starts, so no new one is made, and its count goes on: it is given up once ten seconds of sampling have passed since it was made, adding up the sampling of both runs. The time between the runs does not count, since the first read of a run has no time before it. The request ends with no answer, so the last good answer stays, and the source asks again as after any answer that is no use: at the next read while an interface present has no answer, otherwise after a minute. The call itself cannot be stopped. It holds the one thread the source asks System Configuration on (`OffPoolReader`, [disk.md](disk.md) §3), and while it is stuck each new request fails at once and makes no second call. When it returns, the next request is answered. Until then a new interface whose link type may be a port's keeps the totals unknown; every other reading goes on. Tested with a call held by a gate (`NetworkSourceStuckKindsTests`), not seen on a Mac.

## 4. Platform fact: the routing table's counters are coarse

The ticket first named the routing table's interface list, the `NET_RT_IFLIST2` sysctl (`if_msghdr2`, `if_data64`), and so did architecture §6. On macOS 27.2.1, for a process without a private entitlement, it gives each byte counter **wrapped at 2^32 and rounded down to a multiple of 1,024**. `getifaddrs`' link-level `if_data` gives the same values. The interface MIB gives the full counters, equal to `netstat -ibn` byte for byte. `netstat` is signed with the private entitlement `com.apple.private.network.statistics`.

One process read the counters both ways at one moment, and `netstat -ibn` ran right after it; nothing had changed in between.

| Interface | Bytes | `netstat -ibn` | That, modulo 2^32 | `NET_RT_IFLIST2` | Interface MIB |
|---|---|---|---|---|---|
| en0 | received | 64,846,220,462 | 421,711,022 | 421,710,848 | 64,846,220,462 |
| en0 | sent | 15,255,410,643 | 2,370,508,755 | 2,370,507,776 | 15,255,410,643 |
| lo0 | received | 89,219,769,176 | 3,320,423,256 | 3,320,422,400 | 89,219,769,176 |
| awdl0 | received | 1,998,650 | 1,998,650 | 1,997,824 | 1,998,650 |
| awdl0 | sent | 3,206,145 | 3,206,145 | 3,206,144 | 3,206,145 |
| utun0 | sent | 80 | 80 | 0 | 80 |

Rates from the routing table's counters are right to within 1 KiB per read (a 1 GiB loopback transfer agreed to 0.44%), but its since-boot counters are wrong, and they wrap every 4 GiB, which a 1 Gb/s link passes in about 34 seconds.

## 5. Checked against the system

### 5.1 Counters against `netstat`

The source read every interface, then `netstat -ibn` ran (`-n`, so it looks up no names), then the source read again. Every interface's `netstat` figure has to lie between the two reads; with nothing changing in that time, all three were equal for all 29 interfaces.

| Interface | Received: source, netstat, source | Sent: source, netstat, source |
|---|---|---|
| en0 | 64,849,372,821 (all three) | 15,261,640,470 (all three) |
| lo0 | 89,221,402,802 (all three) | 89,221,402,802 (all three) |
| awdl0 | 1,998,650 | 3,206,145 |
| bridge100 | 0 | 37,758,845 |
| bridge101 | 0 | 5,051,542 |
| vmenet0 | 92,499 | 2,533,258 |
| vmenet1 | 91,190 | 2,525,771 |
| utun1 | 0 | 57,278 |
| utun2 | 0 | 57,218 |
| utun3 | 0 | 57,218 |
| utun5 | 7,800 | 4,605 |
| utun6 | 0 | 57,278 |
| nan0 | 0 | 26,820 |
| utun0 | 0 | 80 |
| anpi0, anpi1, anpi2, ap1, bridge0, en1 to en6, gif0, llw0, pktap0, stf0 | 0 | 0 |

### 5.2 Loopback rate against a known transfer

A TCP connection over 127.0.0.1, inside the test process, carried a known number of bytes. The source was read just before the transfer began and just after the other end had read every byte, with the time between the two reads as the context's elapsed time. Loopback counts each packet once sent and once received, so both rates should equal the transfer's size over that time, plus TCP and IP headers and acknowledgements, and any other software's loopback traffic.

| Transfer | Time between reads | Known rate | lo0 received rate | lo0 sent rate | Difference |
|---|---|---|---|---|---|
| 64 MiB | 19 ms | 3,475.5 MB/s | 3,492.7 MB/s | 3,492.7 MB/s | +0.50% |
| 256 MiB | 74 ms | 3,648.6 MB/s | 3,664.4 MB/s | 3,664.4 MB/s | +0.43% |
| 1,024 MiB | 266 ms | 4,041.4 MB/s | 4,059.3 MB/s | 4,059.3 MB/s | +0.44% |

The difference is the headers: about 52 bytes for each segment of up to 16 KB on loopback, about 0.3%, plus acknowledgements.

## 6. Cost

Release build; each step called thousands of times in a row and averaged. Wall time from `ContinuousClock`; CPU time is the whole test process's (`CLOCK_PROCESS_CPUTIME_ID`), so it includes work the source hands to its own queues. 29 interfaces.

| Step | Calls | Wall time per call | CPU time per call |
|---|---|---|---|
| Counter read: every row of the interface MIB | 5,000 | 18 µs | 18 µs |
| Readings from two snapshots | 5,000 | 21 µs | 21 µs |
| **One whole read**, one a second, with System Configuration asked every 60th read beside it | 5,000 | **45 µs** | **70 µs** |
| System Configuration's kinds | 50 | 2.5 ms (1.4 to 8 ms over several runs) | 2.4 ms |
| Facts | 500 | 58 µs | 58 µs |

At one read a second, the source uses about 70 µs of CPU a second, 0.007% of a core. About 40 µs of that is System Configuration's answer once a minute, spread over the minute; the read itself is the other 30 to 45 µs. System Configuration is asked on the first read of each sampler run, when any new interface appears, and after every minute of sampling, beside the read and off the shared cooperative pool, so no read waits for it. The routing table's list, no longer used, cost 137 µs for the same interfaces.

Measured again after the requests to System Configuration moved to the framework's reader (M1-20), back to back with the code before it, two rounds each: one whole read 46 to 47 µs of wall time and 69 to 70 µs of CPU before, 47 µs and 70 µs after; System Configuration's kinds 1.31 ms before, 1.30 to 1.31 ms after. No difference.

**Memory.** Each interface has four metrics, so this Mac's 29 interfaces and the seven other metrics make 123 metrics. By architecture §6.4's figure of about 84 KB per metric read every second for an hour, the rings would hold about 10 MB at most.

To reproduce (about two seconds; it makes traffic on loopback only):

```
SIGHT_MEASURE=network swift test -c release -Xswiftc -enable-testing \
    --package-path Packages/SightVitals --filter NetworkSourceMeasureTests
```

## 7. Left out, and why

| Left out | Why |
|---|---|
| The public address | It needs a call to an outside service, made only when the person asks (CLAUDE.md hard rule 6). Its own ticket |
| Wi-Fi name and signal | They need Location permission. Priority P1 |
| Network use per process | Nothing documented gives it without the network filter (spike S7 §4.2) |
| Session totals (VIT-4) | Bytes since the app started are worked out by whoever shows them, from the rates or the counters; the source gives the figures they need |
| Packets, errors, drops, link speed | Not asked for by VIT-4. The same MIB row has them (`ifi_ipackets`, `ifi_ierrors`, `ifi_iqdrops`, `ifi_baudrate` and others) if a screen needs them |

No undocumented interface was needed.

## 8. Watch

- **The MIB's counters are exact for an ordinary process; the routing table's are not (§4).** That looks deliberate, so Apple may coarsen the MIB the same way in a later release. If it does, the since-boot counters become approximate: rounded down, and wrapping at 2^32. The source then still reports honestly: a counter that wraps reads as a counter that went backwards, so that read's rate for the interface, and the total rate, are unknown, never negative and never a spike; between wraps the rates are right to within the rounding per read. The live tests check only what holds either way, so they would keep passing. Run the measurement above on each new macOS release: its comparison with `netstat` shows the change at once. The network row of architecture §6 is marked **Verify** for this reason.
- **Memory with many interfaces.** A Mac with many tunnels and virtual machine interfaces has many rings (§6). If the memory budget (NFR-2) gets tight, readings could be limited to interfaces that are up, or that count toward the totals, plus loopback.
