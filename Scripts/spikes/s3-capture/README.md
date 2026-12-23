# s3-capture

Spike S3: how can a Mac app record the packets of one program, and only that program's, in a file Wireshark opens (`docs/engineering/architecture.md` §10; `docs/planning/backlog.md`, M0-10)? This folder holds the first parts: two small tools that check a capture against traffic whose owner is known, the steps of two sittings on the test Mac, and what the first one showed.

What it is, and what it is not:

- **Nothing here captures a packet.** Neither tool opens a capture device. In the sittings the capture is made by Apple's own `tcpdump`, started by the owner on the test Mac, and handed to `s3-tally` through a pipe.
- **Neither tool runs as root.** Both refuse to start as root, before they do anything else.
- **On a development Mac it is built and tested, nothing more.** `s3-lab` is not run there, since it makes traffic and starts programs; the tests stand in for everything it does outside its own process, and connect only to loopback addresses.
- **It is a spike, not the product's recorder.** The capture engine (milestone M4) is written fresh. One thing here is the product's: every pcapng file is read and written by `Packages/SightCapture`.

```
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path Scripts/spikes/s3-capture
```

`Scripts/check` runs these tests with the other packages'.

## What is here

| Path | What it is |
|---|---|
| [`SITTING-1.md`](SITTING-1.md) | The steps of the first sitting on the test Mac |
| [`SITTING-1-REPORT.md`](SITTING-1-REPORT.md) | What that sitting showed, and what it left open |
| [`SITTING-2.md`](SITTING-2.md) | The steps of the second sitting, which asks what the first left open |
| `Lab/` | `s3-lab`: makes known traffic, and writes the truth file: which of its processes had which ends of which connections |
| `Tally/` | `s3-tally`: reads a capture from its standard input, compares it with the truth file and prints counts |
| `Shared/` | What both use: the truth file, the kinds a report is made of, the fixed names |
| `Samples/` | Three small pcapng files made up by the tests, with no capture |
| `Tests/` | The tests, and what they build made-up packets and captures with |

## s3-lab

```
s3-lab known --truth <new file>
s3-lab load  --truth <new file>
```

`known` makes a little of each kind of traffic whose label is in question. `load` makes much of it. What the lab itself does is fixed in the code (`Fixed`, `LabPlan`): whom it talks to, how often, and what it sends. Its transfers, its datagrams and what its copies send are one repeated byte; its page requests, its name lookups and its answers to a child are short fixed texts, but for the time and a count in each name it looks up. Two things are not up to the lab: what `example.com` answers, and `networkQuality`, which picks Apple's servers itself and exchanges as much with them as the link allows, for up to 90 seconds.

| Command | Group in the reports | What it does |
|---|---|---|
| `known` | `loopbackTCP`, `loopbackUDP` | Connections inside the tool itself, over IPv4 and IPv6 loopback |
| | `pageSocket`, `pageNetwork` | Fetches the page of `example.com`, once over a plain socket and once with TLS over Apple's Network framework |
| | (no group: a system service sends them) | Looks up five names under `example.com` that do not exist, new ones each run |
| | `shortChild` | Starts forty copies of itself, one after the other, each of which lives about 20 ms and makes one connection to its parent on 127.0.0.1 |
| | `otherNameChild` | Starts `/usr/bin/curl` once, against its own server on 127.0.0.1 |
| `load` | `bulk` | 256 MiB each way on one loopback connection |
| | `load` | Runs Apple's `/usr/bin/networkQuality` once, which measures the link against Apple's servers. It is kept to HTTP/2, which is TCP, so that a lost packet shows |

It listens on loopback addresses only, never on one another device can reach. It ends no process but the ones it started, and the system ends it after 170 seconds whatever it is doing.

**The truth file** holds process numbers, port numbers and the addresses the lab itself connected to. It is made for `s3-tally` and stays on the test Mac: it is readable by its owner only, written under another name and then renamed, so that `s3-tally` never sees half of it, and never written over a file that is there.

## s3-tally

```
… | s3-tally --truth <file the lab will write> [--sample <new file>] [--seconds 1-180] [--packets 1-5000000] [--linger 1-30]
```

It counts packets as they come, waits for the lab's truth file to appear, reads for `--linger` more seconds (3), and then compares and prints. It also stops when the capture ends, at its packet limit, and after `--seconds` at the latest (180). When it stops it closes its end of the pipe. Control-C does not stop it: that is for the capture tool, whose end ends the stream, so the report is still made.

**What it reads is untrusted.** The bytes come from a network. Each length is checked before it is used, no read goes past the bytes it was given, and the tests feed it captures changed at random and random bytes, from fixed seeds. A stream that breaks the format's rules is not read further: the report says which rule, and still counts the packets in front of the fault. If the stream stops inside a block, the report says how many bytes were left over (`stream.bytesLeftOver`).

**What it looks at.** The headers of each packet as far as the TCP or UDP header, and the label that names its program. Never a payload. In the blocks a capture tool adds of its own, it looks for what it knows of the lab, its process numbers and its program name; and in the packets' options, for a number that is one of those process numbers or refers to such a block. In one type of those blocks it also reads the process number and the name of every program, which are compared and counted, and never reported (both below).

**What it keeps.** Counts, for up to 8,192 one-way flows and 12,288 kinds of option in them. Until the end of the run also the start of the capture tool's own blocks, up to 512 KiB of them, up to four numbers for each kind of option, the process numbers of up to 4,096 blocks and up to 512 different names of at most 64 bytes, and with `--sample` up to 8 MiB of packets: in memory only.

The bound of 32 MiB for the whole process is for the runs without `--sample`, which see every program's packets. A test adds up the limits of what is held at once: under 16 MiB without `--sample`, and under 32 MiB with it. The rest is the process itself. Before sitting 1, with every limit full, the footprint of the release build was measured at 15.9 MiB, and at up to 35.6 MiB with `--sample`, on a stream made for that. The second way of naming a program came after that, so those two figures are to be measured again (**Verify**).

**What it writes.** The report, to its standard output. With `--sample`, one more file of at most 10 MB, once the truth file has been read. Without a truth file nothing is written.

- A packet goes into the file only if it is on a connection the truth file lists, and no published source of labels names another program for it. The second way of naming programs (below) has no say: for a few of the lab's own packets it names a system service first, and those belong in the file.
- What the capture says about the Mac beside the packets is left out: the interfaces' descriptions keep no name, address or hardware. So are comments, and every block and option of the capture tool's own, since nothing here can say which program they are about.
- **The packets are written whole, so the file is private.** They hold the hardware addresses of the Mac and its router, the Mac's network address and, in the header of the `pktap` device, the interface's name. That is why the file never leaves the test Mac and is deleted there.

### Where a program's name can come from

`s3-tally` names a packet's program in two ways, and counts each source of labels on its own.

**The first way** is what has a published description this project may use:

| Source | What it is |
|---|---|
| `tapProgram`, `tapEffective` | The header the `pktap` device puts before each packet: the process, and the process the traffic is carried for |
| `standardOption` | The process option of the pcapng draft |

Neither description is Apple's. In sitting 1 the capture had neither of the two: Apple's `tcpdump` names programs in blocks of its own.

**The second way** reads those blocks where sitting 1 found the lab's process numbers and name in them, and nowhere else (`Tally/OwnPrograms.swift`, `Tally/OwnLabels.swift`). It is written from [sitting 1's report](SITTING-1-REPORT.md) alone, has its own part of the report (`ownLabels`), and changes no figure of the first way:

| Source | What it is |
|---|---|
| `ownFirst` | The packet's option of code 0x8001: four bytes, the place of a block among those of type 0x80000001 in its section, counted from 0. The block starts with the process number, and has the program's name from offset 8 |
| `ownSecond` | The option of code 0x8003, on few packets, which leads to a block in the same way |
| `ownTogether` | The second where it names a program, otherwise the first |

Sitting 1 showed where the name stands in the lab's own blocks. That it stands there in every other program's is supposed, and so is the form behind it: that what follows the number is an option list as the pcapng draft lays one out, with the name as its first value. It fits the lengths of the blocks sitting 1 counted, and `ownLabels.blocks.listed` says how many blocks read so (**Verify**). In a block that does not, the name is taken to end at its first zero byte.

A label is **right** when it names the process that had that end of the connection: for a packet sent, the end it came from; for one received, the end it went to. On loopback one packet is seen both ways, and each copy has its own right answer.

**What it cannot read.** The pcapng draft leaves a range of block types and option codes for local use. No source this project may use says what is in them, and sitting 1 showed one Mac's use of one type and two codes. What else they hold is not known here, nor whether another version of macOS does the same. So `s3-tally` goes on looking, whatever the second way finds:

- It counts such blocks by type and length, and such options by code and length (`stream`).
- It knows the lab's process numbers from the truth file, and looks for each of them in the first 512 bytes of the blocks, at every offset and in either byte order, and for the lab's program name. The report gives the places (`localBlocks`): the block's type, the body's length, the offset, how often a number or the name stood there, and how many different numbers did. It never gives a value, and says nothing of the other programs' blocks but how many there are and how long.
- For the packets on the connections the truth file lists, and no others, it reports which options they carry, by code, length and count (`labOptions`). An option of four bytes that the draft does not define is also tried as two things: as the process number itself, and as the position of a block in its section. The second is how the draft has a packet name its interface, by a number of 32 bits counted from 0. Here it is tried in four ways: counted among the blocks of the same type or among all blocks, from 0 or from 1. For the number itself and for each of the four ways, the report says how often it led to a process number of the lab's (`ofLab`), and how often to that of the packet's own process (`ofOwner`). It never gives the number. In a longer or shorter option no number is looked for: only its code and length are told.

A place that comes about once for each process of the lab, with as many different numbers, is where the tool writes the process number. A place that comes once is likely chance. In the same way, an option that has `ofOwner` at or near its `count` holds the process number, and one that has that in one of its `positions` is how a packet refers to its block. One trap showed in sitting 1: where nearly every packet of the lab has one owner, an option that always has the same small number looks as if it led to the owner's block. If there was no room for every block or option (`localBlocks.blocksNotHeld`, `labOptions.notHeld`), a table that shows nothing proves nothing.

## The reports

Both tools print one JSON report (`Lab/LabReport.swift`, `Tally/TallyReport.swift`). The lab's is in a format of version 1. The tally's is in version 2, which added `ownLabels` to what sitting 1's reports had. **A report holds 64-bit numbers, true or false, and names from fixed lists, and nothing else**: no address, host name, port, process number or program name. A test walks a filled report of each tool and fails on a field of any other kind.

Of the tally's report:

| Field | What it says |
|---|---|
| `ending`, `truth` | Why it stopped reading, and whether the truth file was read. A run counts only when `truth` is `read` |
| `started`, `ended`, `usage` | The times, on two clocks, and what the tool itself used |
| `stream` | What the capture was made of: blocks by type, options by code, packets, the bytes left over at the end, and why reading stopped if a rule was broken |
| `links` | Packets by kind of interface, by the kind of link-layer header, and by what the headers said |
| `tap`, `sources`, `directions` | The headers of the `pktap` device; how many packets each source of the first way named a program for; and how many packets had any such label, sent and received apart |
| `localBlocks` | The capture tool's own blocks: how many, and the places in them where a process number or the name of the lab's stands |
| `labOptions` | The options of the lab's own packets by code, length and count, and which of them hold a process number or lead to such a block |
| `ownLabels` | Everything of the second way, and nothing of it anywhere else. `blocks`: how many describe a program, how many read as supposed, how many different numbers and names. `options`: for each of the two, how many packets have it, and how many of its numbers led to no block (`past`), to a block that came only later (`foundLater`) or to a program (`named`). `ways`: on how many packets the two ways agree, differ, or only one names a program. `groups`, `load`, `others`: as the fields of those names below |
| `groups` | For each group of the lab's traffic: how many of its connections' ends were seen; the bytes missing, from the TCP sequence numbers; and for each source of labels how many packets it named rightly and wrongly. `tied` counts the packets that can be given to their program through another packet of the same connection |
| `others` | Everything else, as counts only, with the bytes missing from its TCP connections, and the packets a system service carried for the lab apart |
| `sample` | What went into the sample file, and what was left out and why |

## The sample files

`Samples/` holds the same ten made-up packets three times, between addresses set aside for documentation, with their program named in three ways: `1-label` in the `pktap` header, `2-number` by the pcapng draft's process option (a number and no name), `3-both` with both. No packet in them was ever on a network. Each file states that up to 524,288 bytes of a packet were kept: the draft allows a 0 there, for no limit, but the `tcpdump` of macOS 27 was seen to refuse the packets of such a file. Opened in Wireshark, they show which way gives a program's name there. A test holds each file to what the code makes, byte for byte. To write them again after a change:

```
S3_WRITE_SAMPLES="$PWD/Scripts/spikes/s3-capture/Samples" DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
    swift test --package-path Scripts/spikes/s3-capture --filter "the files can be written again"
```

## Limits

- **A gap is a gap in what `s3-tally` was given.** A packet the network itself lost and sent again fills its gap. One that was never sent again would show as missing though no capture lost it.
- **UDP has no sequence numbers**, so a lost datagram shows only as a lower count of packets.
- **Late packets can be missed.** Packets the capture tool hands on more than `--linger` seconds after the lab is done are not read.
- **`networkQuality`'s connections are not in the truth file**, only its process number. Its packets are found by their label, so the report cannot say whether that label is right, and packets with no label are counted among the others. If the group `load` has no `flows`, its 0 missing bytes say nothing. Then `ownLabels.load` may, by the second way; and `others.missingBytes` does, for all of the Mac's other TCP connections together.
- **A flow that was never seen has no missing bytes.** `missingBytes` counts gaps between packets that came. Where a filter or a loss takes every packet of one direction, only the lower count of `packets` and of `endsSeen` shows it.
- **The page over the Network framework** may be carried by a system service or by the process itself. The report shows which.
- **Not run on a development Mac, so not covered by a test:** the page fetches, the name lookups, the children, `curl` and `networkQuality`. The names of the three numbers kept from `networkQuality` are to be confirmed on each macOS version (**Verify**).

## Sources

The formats are written from:

- the pcapng and link-type drafts of the IETF (draft-ietf-opsawg-pcapng, draft-ietf-opsawg-pcaplinktype), through `Packages/SightCapture`; the ranges for local use are the first draft's;
- the published description of the `pktap` header: <https://www.tcpdump.org/linktypes/LINKTYPE_PKTAP.html>;
- the packet headers' RFCs: 791, 768, 9293 and 8200;
- the manual pages `tcpdump(1)`, `bpf(4)` and `networkQuality(8)`, and the header `pcap/dlt.h`, of macOS 27;
- for the second way of naming a program, what the reports of sitting 1 counted on one Mac with macOS 27.2.1 ([`SITTING-1-REPORT.md`](SITTING-1-REPORT.md)), and no other source.
