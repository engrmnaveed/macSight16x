# Sitting 1: Apple's `tcpdump`, checked against known traffic

About 75 minutes on the dedicated test Mac, about 20 of them the owner's. Nothing is installed but Wireshark, nothing is loaded, and none of our code runs as root.

**What the owner says yes to.** Besides Apple's `tcpdump`, which the owner starts, the lab tool `s3-lab` makes traffic and starts programs. These are all of them, and this is where each sends traffic:

| Program | How often | Where it sends traffic |
|---|---|---|
| `s3-lab` itself | 3 times `known`, 4 times `load` (5 with run 3b) | Inside the Mac, on loopback addresses; and, in `known` only, the page of `example.com`, fetched twice each time, and five names under `example.com`, looked up through the system's resolver |
| Copies of `s3-lab`, which it starts | 40 in each `known` | To the `s3-lab` that started them, on 127.0.0.1 |
| `/usr/bin/curl`, Apple's | Once in each `known` | To the `s3-lab` that started it, on 127.0.0.1 |
| `/usr/bin/networkQuality`, Apple's speed test | Once in each `load` | **To Apple's servers on the internet, as much as the link allows, for up to 90 seconds each time.** On a fast link that is gigabytes, so do not use a metered one |
| `/sbin/ping`, in run 4 | Once | To 127.0.0.1 |

`s3-tally` sends nothing. After run 2, `tcpdump` is started once more, without `sudo`, by the agent or the owner: it reads the sample file, which holds the lab's own packets only, and captures nothing. Only counts of it are kept. No other program is started by these steps but Terminal's own commands, and Wireshark at the end to open files.

It answers, with figures: does macOS say which program each packet belongs to, for packets sent and received, and is it right? Can Apple's tool keep to one program? What is lost, and what does it cost? Can the tool give up root, and does it stop when nobody reads it? Does Wireshark open the result?

**One answer may have to wait.** `s3-tally` reads a packet's program from the header the `pktap` device puts before it. If `tcpdump` writes the names only in blocks of its own, whose layout is not known, the runs show where in those blocks a process number and the lab's name stand, and which option of a packet leads to its block or holds the process number itself (README, "What it cannot read"). If these are found, no second sitting is needed for the layout. How many labels are right in each group of traffic stays open until `s3-tally` can read those blocks.

## Who does what

- **The owner** types every line marked **Owner**. Those are all the lines with `sudo`, and each needs their password or uses it again. **No agent runs a `sudo` line, on any Mac.**
- **An agent on the test Mac**, or the owner, does the rest. Before anything starts, the owner says yes in chat to the runs listed here, to the programs in the table above and to the reading of the sample file after run 2. A run that is not listed needs its own yes.
- Two Terminal windows, both in the folder `~/s3`: **window A** is the owner's, for the captures; **window B** is for the lab and the notes.

## Rules for the whole sitting

- **A capture sees every program on the Mac**, not only the lab. So quit every other app first, and sign in to nothing personal. Except in run 2, packets are only counted, in memory, and never written.
- **No capture file leaves the test Mac.** What leaves it is the reports (numbers only) and the notes.
- Write no address, host name or program name from a capture into the notes, but `s3-lab`, `curl`, `networkQuality` and `mDNSResponder`.
- Never add `-I` (Wi-Fi monitor mode) to a line. The lines below do not use promiscuous mode either: `tcpdump(1)` says the `pktap` device never does.
- **Do not install ChmodBPF**, which Wireshark's installer offers. It lets ordinary programs capture packets.

**Stop, write down what happened, and go to "Tidy up" if:**

- a packet of another program is in a file that was kept (delete that file first);
- the network slows down or stalls;
- a capture still runs 5 seconds after Control-C, or after 3 minutes without it;
- an interface is still there that was not there before;
- macOS shows a prompt these steps do not name;
- run 4 shows `tcpdump` still running as root.

**To end a capture at any time:** Control-C in window A. If that does not work, close the window; as a last resort, restart the Mac.

## Before the sitting

**1. Build the tools, on the development Mac.** Build only; do not run them there. Build the commit that was reviewed: the lead names it before the sitting. The first two lines must print that commit and nothing else. If they print a file name, the folder has changes that were not reviewed: stop.

```
git rev-parse HEAD
git status --short
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build -c release --package-path Scripts/spikes/s3-capture
cd Scripts/spikes/s3-capture/.build/release && shasum -a 256 s3-lab s3-tally
```

Write the commit and the two sums down. Copy `s3-lab`, `s3-tally` and the three files of `Samples/` to the test Mac by USB drive, into a new folder `~/s3`. They are not signed with a developer certificate, and need none.

**2. Install Wireshark 4.6 or later on the test Mac (Owner)**, downloaded from wireshark.org, without ChmodBPF.

## Setting up (window B unless it says otherwise)

**3. Check the tools and the Mac.**

```
cd ~/s3 && shasum -a 256 s3-lab s3-tally
sw_vers
ls -l /dev/bpf0
ifconfig -l > interfaces-before.txt
```

The sums match the ones written down. Note the macOS version and build. `/dev/bpf0` should be readable by root alone (`crw-------`): if not, stop, since something has changed it.

If `s3-lab` or `s3-tally` will not start because macOS blocks it, stop. Do not remove a quarantine attribute.

**4. Check that nothing else is in the way (Owner).** In System Settings → General → Login Items & Extensions, no network extension and no Endpoint Security extension of ours is on. Every other app is quit.

**5. Time the lab with no capture.** This is what the runs with a capture are compared with.

```
./s3-lab known --truth truth > known-0.json; rm truth
for i in 1 2 3; do ./s3-lab load --truth truth > load-0$i.json; rm truth; done
```

In `known-0.json`, every step's `completed` should equal its `planned`. If not, note which and find out why first: a capture cannot be checked against traffic that was not made. In each `load` report, `networkQuality.ending` should be `succeeded`.

**6. Make window A ready (Owner).**

```
cd ~/s3 && zmodload zsh/datetime
```

## The runs

Each run goes the same way:

1. **Owner, window A:** paste the run's line. After a moment `tcpdump` says it is listening. Only then go on.
2. **Window B:** paste the lab's line, and wait for the prompt.
3. **Window A:** the capture ends as the run says. Copy to the notes what `tcpdump` printed about packets captured, received and dropped, if it did; the line of times `time` prints for it (user and system seconds); and the `ended` time.
4. **Window B:** look at the report's `ending` and `truth`, then `rm truth`. Both tools refuse to start while the last run's file is there.

`s3-tally` stops by itself 3 seconds after the lab is done, and after 3 minutes at the latest. When it stops, nobody reads the pipe any more, and `tcpdump` should stop at the next packet it writes. **If the prompt of window A is not back 5 seconds after the lab's, press Control-C once and note that it was needed.** `s3-tally` ignores Control-C, so its report is made either way.

**7. The password (Owner, window A).** First, so that typing it does not take time from a run:

```
sudo -v
```

### Run 1: every interface, counted only

**Owner, window A:**

```
time sudo /usr/sbin/tcpdump -i pktap,all -n -U -w - -c 200000 -s 384 | ./s3-tally --truth truth > run-1.json; print -r -- "ended $EPOCHREALTIME"
```

Window B:

```
./s3-lab known --truth truth > lab-1.json
```

`-s 384` keeps the start of each packet only, which is enough for its headers and its label.

### Run 2: the lab only, with a sample file

**Owner, window A:**

```
time sudo /usr/sbin/tcpdump -i pktap,all -n -U -w - -c 200000 -Q "proc = 's3-lab' or eproc = 's3-lab'" | ./s3-tally --truth truth --sample sample.pcapng > run-2.json; print -r -- "ended $EPOCHREALTIME"
```

Window B:

```
./s3-lab known --truth truth > lab-2.json
```

Here `tcpdump` writes only the lab's packets, so once the lab is done there may be no next packet to notice by. Whether it stops by itself is one of the answers: wait the 5 seconds, then Control-C.

`curl`, which the lab starts once, has another name. Its own end of that connection should be missing.

**Drop the password (Owner, window A):**

```
sudo -k
```

**Now look at the report before going on.** In `run-2.json`, `sample.outcome` should be `written`, `others.packets` small, and `sample.namedOtherwise` 0. If `stream.framingRefusal` or `stream.readerRefusal` is there in either report, the capture is not in the form our reader takes: note the value, skip run 3's judgment of losses, and do run 4.

Look at `sources` in `run-1.json` too. If every `labeled` is 0, the capture names programs in blocks of its own or not at all. Copy `localBlocks` and `labOptions` to the notes: they are what the decoder of such blocks is written from. `localBlocks.blocksNotHeld` and `labOptions.notHeld` should both be 0. If one is not, there was no room for all of them, and what the two tables do not show is not known: write the number down with them. Go on with the runs. Their packets, losses, times and costs still count; the rows on labels below stay open.

**Then read `sample.pcapng`, which holds the lab's own packets only, with Apple's own reader (window B, the agent or the owner; no `sudo`).** The line below reads that file and nothing else, and opens no capture device. `-k N` makes `tcpdump` print the program's name with each packet (`tcpdump(1)`): `proc` is the program, `eproc` the one it acts for. The second half of the line looks at both, counts them as they pass and prints six numbers. Nothing else of what `tcpdump` prints is shown or saved: do not run the first half alone. Skip this if `sample.outcome` is not `written`.

```
/usr/sbin/tcpdump -n -q -t -k N -r sample.pcapng 2>/dev/null | LC_ALL=C awk '/^[^ \t]/ { all++; rest = $0; gsub(/[( ]e?proc (s3-lab|curl|networkQuality)?[,)]/, "", rest); if (rest ~ /[( ]e?proc /) other++; else if (/[( ]e?proc curl[,)]/) curl++; else if (/[( ]e?proc networkQuality[,)]/) quality++; else if (/[( ]e?proc s3-lab[,)]/) lab++; else none++ } END { print "all", all+0, "s3-lab", lab+0, "curl", curl+0, "networkQuality", quality+0, "other", other+0, "no name", none+0 }'
```

Copy the line it prints to the notes. What it means:

- `all` should be `sample.packets` of `run-2.json`. If it is less, `tcpdump` does not read the whole file: note it, and do not try another line.
- `s3-lab` equal to `all`: Apple's reader and ours find the same name, and no packet has another beside it. `curl` and `networkQuality` should be 0: the run's filter leaves the first out, and `known` does not start the second.
- `no name` equal to `all`: neither `proc` nor `eproc` has a name, so the packets have no `pktap` header that `tcpdump` reads. The file holds no block of `tcpdump`'s own, so a name that stood only in those cannot show here.
- **`other` above 0: another program is named, as `proc` or as `eproc`. Delete the file, note that it happened (not the name), and stop.**

The form of the names in the line, `(proc s3-lab, eproc …)`, was seen on made-up files with a `pktap` header, on macOS 27 (**Verify** on a real capture).

### Run 3: under load

**Owner, window A:**

```
sudo -v
time sudo /usr/sbin/tcpdump -i pktap,all -n -U -w - -c 4000000 | ./s3-tally --truth truth --linger 20 > run-3.json; print -r -- "ended $EPOCHREALTIME"
```

Window B:

```
./s3-lab load --truth truth > lab-3.json
```

**This time the owner presses Control-C once, as soon as window B's prompt is back** (within 20 seconds). `tcpdump` then prints how many packets it dropped, which it may not do when it ends any other way.

**Run 3b, only if** `tcpdump`'s user and system seconds together are more than a tenth of the seconds `networkQuality` took (`networkQuality.elapsedNs` in `lab-3.json`). Those seconds include the loopback transfer, which is far faster than any link, and this run leaves it out. The lines are for the interface `en0`, which is Wi-Fi on most Macs. If the network is on another one (`route -n get default` in window B names it), do not change the line: skip this run and note it.

`rm truth` in window B first. **Owner, window A:**

```
time sudo /usr/sbin/tcpdump -i pktap,en0 -n -U -w - -c 4000000 | ./s3-tally --truth truth --linger 20 > run-3b.json; print -r -- "ended $EPOCHREALTIME"
```

Window B:

```
./s3-lab load --truth truth > lab-3b.json
```

The owner presses Control-C once, as in run 3.

### Run 4: root given up, and a reader that leaves early

Window B first, so that there is always a next packet. It lasts two minutes, which leaves time to type a password:

```
ping -i 0.2 -c 600 127.0.0.1 > /dev/null
```

**Owner, window A:**

```
time sudo /usr/sbin/tcpdump -i pktap,all -n -U -w - -c 200000 -s 384 -Z "$USER" | ./s3-tally --truth truth --seconds 20 > run-4.json; print -r -- "ended $EPOCHREALTIME"
```

While it runs, the owner opens Activity Monitor, finds the one row `tcpdump`, and notes whether its user is `root` or their own account. Do not note any other row. `-Z` gives up root only after the capture device is open, so packets should still arrive.

No lab runs, so there is no truth file: the report's `ending` is `timeLimit` and its `truth` is `missing`, as it should be. This time **do not press Control-C** unless `tcpdump` is still running 5 seconds after `run-4.json` has something in it. When the run is over, Control-C in window B ends `ping`.

**Drop the password (Owner, window A):**

```
sudo -k
```

**8. Look for anything left behind (window B).**

```
ifconfig -l > interfaces-after.txt; diff interfaces-before.txt interfaces-after.txt && echo same
ls -l /dev/bpf0
```

## Wireshark

**9. Open four files, one after the other**, as an ordinary user: `1-label.pcapng`, `2-number.pcapng`, `3-both.pcapng`, then `sample.pcapng`. Wireshark may say it is not allowed to capture on this Mac. That is right: leave it so, and never start a capture in it.

For each file, note:

- whether Wireshark shows any warning or error when it opens the file;
- how many packets it shows. The three made-up files have ten each; `sample.pcapng` has as many as `sample.packets` in `run-2.json`;
- whether a packet's details show a program's name, a process number, both or neither, and under which heading.

In `sample.pcapng`, also look for any program name but `s3-lab`. **If there is one, delete the file, note that it happened (not the name), and stop.**

The three made-up files also settle which way of writing a program's name Wireshark shows, which M4-01 left open (`docs/decisions.md`, decision 55).

## What the runs should show

| What | Where to look | Good enough |
|---|---|---|
| Nothing of the lab's was lost | Runs 1 and 2: `missingBytes` in every group but `otherNameChild` in run 2, and `endsSeen` against `ends` | 0 missing, all ends seen |
| The labels are there and right | Run 1: for each group, the best source's `right`, `wrong` and `tied` against `packets`, sent and received apart | 99% `tied`, 0 `wrong`. Open if every `labeled` in `sources` is 0 |
| Where the tool's own blocks hold a process number, and the lab's name | Run 1: `localBlocks.places` | A finding: a place with a `count` and `differentNumbers` near the 42 processes of `known` (`labNumbers`), and one of the form `labName` with a `count` near 41, or none. `localBlocks.blocksNotHeld` 0, or a "none" means nothing |
| How a packet says which program it is of, if by an option of the tool's own | Run 1: `labOptions.options` | A finding: an option whose own `ofOwner` is at or near its `count` (it holds the process number), or one with a row of `positions` where that is so (it refers to a block), or none. `labOptions.notHeld` 0 and `localBlocks.blocksNotHeld` 0, or a "none" means nothing |
| Apple's reader finds the same name | The line printed after run 2 | A finding: `s3-lab` equal to `all`, or `no name` equal to `all`. Never `other` above 0 |
| Name lookups can be given to the program that asked | Run 1: `others.carriedForLabNameLookups`, or `others.carriedForLab` if the Mac encrypts its lookups | More than 0. How many is a finding, not a pass or a fail. Open if every `labeled` is 0 |
| The link's full speed is recorded whole | Run 3: `flows` and `missingBytes` in the group `load`, and the packets `tcpdump` says it dropped | `flows` more than 0, and 0 missing and dropped. With 0 `flows` the group's 0 means nothing: then `others.tcpFlows` more than 0 and `others.missingBytes` 0 show the same for all TCP together, and anything above 0 there leaves the row open. Losses in `bulk`, on loopback, are noted and not judged |
| It costs little | Run 3 or 3b: `tcpdump`'s user and system seconds over the seconds `networkQuality` took | Under a tenth of one core |
| It does not slow the network | `networkQuality`'s three figures in `lab-3.json` against the three `load-0` reports | Within the spread of those three |
| It ends when its reader goes | Runs 1 and 4: the `ended` time printed against `ended.wallMs` in the report | Within one second |
| It can give up root | Run 4: Activity Monitor, and `stream.packets` | Not `root`, and packets still counted |
| Wireshark opens it | Step 9 | No warning, and the program named. `sample.pcapng` names one only if the packets have the `pktap` header: it holds no block of `tcpdump`'s own |

Two more findings come from the reports alone: which link-layer headers the packets have on each kind of interface (`links`), and whether `-s` counts the label (`stream.largestCapturedBytes` in run 1: 384 if it does, more if it does not).

## Tidy up

**10. First drop the password (Owner, window A)**, also when the sitting was stopped early:

```
sudo -k
```

Copy the reports (`*.json`) and the notes to the USB drive. Look through the notes once more for an address or a name that should not be there. Then delete the capture and the rest:

```
rm sample.pcapng interfaces-before.txt interfaces-after.txt
```

When the reports have been read on the development Mac, delete the folder `~/s3`, and move Wireshark to the Trash if a second sitting does not need it. Everything in the folder belongs to the owner's account: no step here needs `sudo` to undo it.

**What was not tested here** goes into the report as open: a VPN's tunnel, macOS 26, and any Mac but this one.
