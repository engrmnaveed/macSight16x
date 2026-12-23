# Sitting 1: what it showed

Ticket M0-10. The question of [`SITTING-1.md`](SITTING-1.md): does macOS say which program each packet belongs to, and is it right? Can Apple's `tcpdump` keep to one program? What is lost, and what does it cost? Can the tool give up root, and does it stop when nobody reads it?

Held on 23 December 2026: one sitting, one Mac, macOS 27.2.1. The figures are from one run of each kind, so treat them as sizes, not constants. This is not the spike's report: that recommends a capture path, and follows the sittings.

## 1. The answer

**macOS says which program a packet belongs to, for nearly all of the lab's packets, but not where the lab tool looked.** The header of the `pktap` device, which has a published description, does not reach the stream `tcpdump` writes. Apple's tool names programs in blocks of its own instead. The sitting showed where those blocks have the process number and the name, and which option of a packet leads to its block. Nothing published that this project may use describes them.

- **How many labels are right is still open**, group by group. The tally that ran could not read those blocks. It can now, and sitting 2 asks again.
- **Keeping to one program with the tool's own filter does not look safe.** It let the lab's packets through, and only five others. But some of the lab's own were missing, and which ones fits the filter better than the drops.
- **Whole packets were lost under load**, and with a buffer of the default size some were lost with little load too. With packets cut short, none were lost in a small run.
- **It costs little and gives up root when told to.** It stopped by itself after its reader had gone in two runs, and did not in the one where no further packet came through its filter.
- **A network interface was left behind.** Section 5 says what is not known about it.

**Keep the plan for now:** path A, Apple's `pktap` device, stays the first candidate. Section 6 says what changes for sitting 2.

## 2. What was run

The page's lines, on the tools built from the reviewed commit. The figures below are named by their field in the two tools' reports, which hold numbers and fixed words only (README, "The reports"). To get such figures again, follow the page.

| Run | Capture | Traffic | How it ended |
|---|---|---|---|
| none | None | `known` once and `load` three times, to compare with | |
| 1 | Every interface, 384 bytes of each packet | `s3-lab known` | By itself, 0.2 s after its reader |
| 2 | The lab only, by the tool's own filter, whole packets | `s3-lab known` | By Control-C. It had not ended 5 s after the lab |
| 3 | Every interface, whole packets | `s3-lab load` | By Control-C, as planned |
| 4 | Every interface, 384 bytes, root given up | `ping` on loopback | By itself, 1.0 s after its reader |

In every `known` run each step was completed as planned, and `networkQuality` succeeded in every `load`.

What differed from the page:

- One other app stayed open: the one whose terminal held window A. So the counts of all programs together hold its packets too. In run 4, `ping` was started when the report file appeared, not before the capture.
- Run 3b was not due, since run 3 cost less than the page's bar.
- **The sitting was stopped before the Wireshark step**, by the page's own rule: an interface was there that had not been there before. Wireshark was installed, without ChmodBPF, and never opened.

## 3. What each run showed

### Losses

| | Run 1 | Run 2 | Run 3 | Run 4 |
|---|---|---|---|---|
| Packets captured, as `tcpdump` says | 3,150 | 2,807 | 473,801 | 435 |
| Packets dropped by the kernel, as it says | 0 | 90 | 78,727 | 0 |
| Packets dropped by its filter | | 640 | | |
| Packets the tally read (`stream.packets`) | 3,149 | 2,807 | 473,801 | 424 |
| Of the lab's connections | 2,955 | 2,802 | 18,003 | |
| Their missing bytes (`missingBytes`) | 0 | 605,849 | 915,775,796 | |
| Missing bytes of all other TCP connections | 0 | none seen | 105,302,979 | |

- **Run 1** lost nothing: 0 missing bytes in every group, and all 92 ends of the lab's connections seen.
- **Run 2** lost 90 packets though the traffic was the same small amount as in run 1. All 605,849 missing bytes are in `loopbackTCP`, the one group that sends as fast as it can. `loopbackTCP` came to 239 packets, and in run 1 to 332. The run differs from run 1 in three things: whole packets, the filter, and a reader that also held the packets for the sample file. **Which of them made the difference is not shown.**
- **Run 3** dropped 78,727 of the 552,529 packets it received, 14%. The transfer on loopback, 512 MiB in 0.1 s, lost most of its bytes. The page notes that and does not judge it, as no link is so fast. `networkQuality`'s own connections could not be told from the others', so **whether the link's full speed can be recorded whole is open**.

The missing bytes of the other connections are not explained. The loopback transfer alone needs at least 55,800 of the packets dropped, as no packet seen held more than 16 KiB. That leaves at most 22,900 for 105 million bytes: 4,600 bytes each, where the packets seen on the link had 1,157 on average. So the drops may not be all of it. What else it is, the reports do not say.

### Labels

Every source of labels the tally knew named a program for 0 packets, in all four runs (`sources`). No packet had a `pktap` header (`tap`): what came out of the pipe were plain packets on two interfaces, loopback and the link. When `tcpdump` read the sample file of run 2, it named no program for any of its 2,802 packets, as the page expects of a file without that header and without the tool's own blocks.

What the capture had instead, in each run:

| | Observed |
|---|---|
| Blocks of type 0x80000001 | 92, 84, 22 and 8 in the four runs. Bodies of 16 to 48 bytes |
| The process number in them | At offset 0, in the section's byte order. In run 1 all 42 processes of the lab were found so, each in two blocks. In run 2, whose filter leaves `curl` out, the other 41; in run 3 both |
| The lab's name in them | At offset 8, in 82 blocks in run 1 and 82 in run 2: two for the lab and for each of its forty copies |
| The body's length | For `s3-lab`, 6 letters, 20 bytes, and 40 in the second block. For the one process of the lab with another name, 16 and 36 in run 1 (`curl`, 4 letters), 28 and 48 in run 3 (`networkQuality`, 14 letters) |
| Option 0x8001 of a packet | Four bytes: the place of a block among those of its type in the capture, counted from 0 |
| Packets that had it, of all programs together | 3,071 of 3,149, 2,807 of 2,807, 469,483 of 473,801, and **only 120 of 424 in run 4** |

**So not every kind of traffic has the option.** Run 4 had no lab, and 378 of its packets were `ping`'s on loopback. At least 258 of those had none. The reports do not say which packets did, or why the others did not.

The other ways of counting that were tried, and the process number itself, do not fit option 0x8001. How often the block it leads to was that of the packet's own program, on the lab's connections (`labOptions`):

| | Run 1 | Run 2 | Run 3 |
|---|---|---|---|
| Packets | 2,955 | 2,802 | 18,003 |
| With option 0x8001 | 2,906 | 2,802 | 18,002 |
| It leads to the packet's own program | 2,900 | 2,795 | 18,002 |
| With option 0x8003 | 6 | 7 | 0 |
| It leads, in the same way, to the packet's own program | 6 | 7 | |

If option 0x8003 is on the very packets that 0x8001 gives to another program, which the counts fit, then the two together give 2,906 of 2,955 packets to their program in run 1, and all of those that came in runs 2 and 3 but one.

One trap, for whoever reads the raw reports. In run 2 option 0x8002 also looks as if it led to the packet's own program, for 2,322 of 2,802 packets. It fits as well that it has one small value on all of them, and nearly all of those packets had one owner. In runs 1 and 3 it leads there for none.

Three things fit these counts. **None of them is shown**, because the reports count options and packets of a group, and not which packet had which option:

- **An opening has no program when it arrives at a listening end.** In run 1, 49 packets had no option 0x8001. The lab's listeners took 43 connections in it, and run 3's one packet without the option fits its one connection.
- **What a plain socket sends to the link has no program.** The other 6 of the 49 fit the 6 packets `pageSocket` sent.
- **What a plain socket receives is given to another program first**, by option 0x8001, and to the right one by option 0x8003. The 6 and 7 packets fit the 6 and 7 that `pageSocket` received.

### Keeping to one program

The filter of run 2 asked for packets whose program, or the one it acts for, is named `s3-lab`. 5 of the 2,807 packets were not on a connection of the lab's: as many as the names it looked up, which a system service asks for. None of them is in the sample file, which held 2,802 packets.

The filter seems to have left out some of the lab's own as well. Against run 1:

| Group | Run 1 | Run 2 | |
|---|---|---|---|
| `loopbackTCP` | 332 | 239 | Most of it fits the 90 packets dropped |
| `loopbackUDP` | 1,600 | 1,600 | |
| `pageSocket` | 6 sent, 6 received | 0 sent, 7 received | **All it sent is missing** |
| `pageNetwork` | 27 | 25 | |
| `shortChild` | 960 | 920 | **40 fewer received: one for each connection** |
| `otherNameChild` | 24 | 11 | 12 are `curl`'s, whose name the filter does not ask for |

By their number alone, the 90 packets dropped could cover the other groups' missing ones too, since 38 packets of the largest size seen would hold all the missing bytes of `loopbackTCP`. What speaks for the filter is which ones are missing: one for each connection a listener took, and all that one socket sent.

That fits the first two guesses above, if the filter goes by the same label: a packet without one would then not pass. Every packet that did pass had option 0x8001. If sitting 2 bears it out, a recorder cannot leave the choice to that filter. It has to capture without it, and to give a packet without a label to a program through its connection, where it has one.

`missingBytes` is 0 for `pageSocket` in run 2, though all it sent is missing: a direction never seen has no gap. The README's limits now say so.

### Cost

| | |
|---|---|
| Run 3 | 1.24 s of processor time in the 26.3 s `networkQuality` took: 5% of one core. It dropped packets, so this is the cost of what it kept |
| Cutting packets short | `-s 384` left at most 228 bytes of a packet. The 156 bytes less are as many as the published `pktap` header has in its first version with all its fields, so the 384 seem to count it (**Verify**) |

`networkQuality`'s three figures, without a capture and in run 3:

| | Without, three times | With a capture |
|---|---|---|
| Down, Mbit/s | 94.0, 90.5, 94.0 | 90.9 |
| Up, Mbit/s | 96.5, 99.9, 83.9 | 97.9 |
| Responsiveness (more is better) | 100, 119, 126 | **58** |

The speeds are within the spread, and the responsiveness is far below it. It is one reading against three, so it is a reason to look again and no more.

### Root, and the end

- With `-Z`, `tcpdump` said that it gave up root, and Activity Monitor showed it under the owner's account. Packets came all the same.
- When its reader had gone, it ended by itself 0.2 s after in run 1, and 1.0 s after in run 4, where a packet came at least every 0.2 s. In run 2 the lab was done, so no further packet passed the filter, and it went on for 25 s until Control-C. It fits that it notices only when it writes.

## 4. The page's table, answered

| What | Answer |
|---|---|
| Nothing of the lab's was lost | **Run 1 yes, run 2 no** |
| The labels are there and right | **Open.** They are there. How many are right, by group and direction, was not counted |
| Where the blocks hold a process number and the name | **Found** |
| How a packet says which program it is of | **Found** |
| Apple's reader finds the same name | `no name` for all 2,802. The sample file holds no block of the tool's own, so this says only that there is no `pktap` header |
| Name lookups can be given to the program that asked | **Open** |
| The link's full speed is recorded whole | **Open** |
| It costs little | **Yes**: 5% of one core, the bar being 10% |
| It does not slow the network | **Speed yes, responsiveness open**: one reading outside the spread |
| It ends when its reader goes | **Not always.** Run 1 in 0.2 s, run 4 in 1.005 s, the bar being 1 s; run 2 not |
| It can give up root | **Yes** |
| Wireshark opens it | **Not held** |

**Established**, for one sitting on one Mac with macOS 27.2.1: where the blocks have the number and the name, that option 0x8001 counts among them from 0, that the published header is not in the stream, that `-Z` works, and that `tcpdump` can go on after its reader has gone.

**Open**: every "Open" and "Not held" above, the three guesses on packets without a label, why most of run 4's packets had none, what makes the loss (size of the packets, size of the buffer or speed), what else the blocks and the other options hold, how a name ends in a block, and any other Mac, version of macOS or VPN.

## 5. The interface that was left

**What is known.** The list of the Mac's network interfaces was written down before the first run and compared once, after run 4. One was new: `pktap0`, with the flag `UP` and an MTU of 0. No other name was new or gone. Whether another interface's flags had changed was not compared by the page's line. It was still there about three minutes later, when no capture was running, and the network worked. Neither lab tool opens an interface, and the four captures were all of `pktap`, so it most likely came with `tcpdump`.

**What is not known:**

- which run left it, as the list was not compared in between. The four differ in how they ended: by themselves in 1 and 4, by Control-C in 2 and 3; and in run 4 the tool had given up root, which it may need to take an interface away. That is a guess;
- whether every capture leaves one, or whether a later capture uses it again;
- whether it goes by itself after a longer time, and whether a restart takes it away;
- whether it costs anything, or lets any program see packets that could not before. The capture devices were as before, readable by root alone.

**Why it matters.** The product's recorder must leave the Mac as it found it. If the system's tool does not always do so, the recorder has to notice and clean up itself, or be made in a way that leaves nothing. Nothing was done about the interface in this sitting.

## 6. What changes for sitting 2

**Keep the plan**, with these changes, all in this folder:

- `s3-tally` reads the tool's own blocks and options, beside the published sources and reported apart (README, "Where a program's name can come from"). It is written from this report alone.
- The list of interfaces is compared after **each** run, their flags included.
- Losses are looked at on the link alone, with packets cut short and whole, and with two sizes of buffer, one change at a time.
- Responsiveness is read three times with a capture and three times without, in turn.
- A second copy of the lab, with the same name, runs beside the one that is checked.
- The Wireshark step is held.
