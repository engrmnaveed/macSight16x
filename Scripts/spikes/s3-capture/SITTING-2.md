# Sitting 2: the Mac is restarted before it, and `pktap0` must then be gone

`pktap0` is the network interface sitting 1 left behind ([`SITTING-1-REPORT.md`](SITTING-1-REPORT.md), section 5). Step 3 checks that it is gone. If it is still there after the restart, that is a finding: note it, and do not hold the sitting.

About 65 minutes on the dedicated test Mac, about 27 of them the owner's. Nothing is installed, nothing is loaded, and none of our code runs as root. The tools are new builds: sitting 1's cannot read what this one asks about.

**What the owner says yes to.** Besides Apple's `tcpdump`, which the owner starts ten times, the lab tool `s3-lab` makes traffic and starts programs. These are all of them, and this is where each sends traffic:

| Program | How often | Where it sends traffic |
|---|---|---|
| `s3-lab` itself | 4 times `known`, two of them at once, and 8 times `load` | Inside the Mac, on loopback addresses; and, in `known` only, the page of `example.com`, fetched twice each time, and five names under `example.com`, looked up through the system's resolver |
| Copies of `s3-lab`, which it starts | 40 in each `known` | To the `s3-lab` that started them, on 127.0.0.1 |
| `/usr/bin/curl`, Apple's, started by the lab | Once in each `known` | To the `s3-lab` that started it, on 127.0.0.1 |
| `/usr/bin/curl`, started by the look | Once before run A, once after each run, and once more where an interface was left | The page of `example.com`, to see that the network answers |
| `/usr/bin/networkQuality`, Apple's speed test | Once in each `load` | **To Apple's servers on the internet, as much as the link allows, for up to 90 seconds each time.** Eight times is gigabytes, so do not use a metered link |
| `/sbin/ping`, in runs H and I | Twice | To 127.0.0.1 |

`s3-tally` sends nothing. No other program is started by these steps but Terminal's own commands, and Wireshark at the end to open files. Wireshark is on the Mac since sitting 1.

It answers, with figures:

- **(a) Which run leaves an interface behind?** The list is compared after each run.
- **(b) Does the label hold?** For the lab, for the programs it starts, for a second program beside it with the same name, and for the few packets that have a second option.
- **(c) What is lost at the link's full speed**, with packets cut short, with whole packets, and with whole packets and a larger buffer?
- **(d) Does a capture slow the network's answers?** Three readings with one and three without, in turn.
- **(e) Does Wireshark open the result**, and what does it show?
- **(f) How do the tally's two ways of naming a program compare?**

## Who does what

- **The owner** types every line marked **Owner**. Those are all the lines with `sudo`, and each needs their password or uses it again. Each stands on this page as it was reviewed: none is changed at the sitting. **No agent runs a `sudo` line, on any Mac.**
- **An agent on the test Mac**, or the owner, does the rest. Before anything starts, the owner says yes in chat to the runs listed here and to the programs in the table above. A run that is not listed needs its own yes.
- Two Terminal windows, both in the folder `~/s3-2`: **window A** is the owner's, for the captures; **window B** is for the lab, the looks and the notes. Window A may be a tab whose text the agent can read, so that it takes the notes. The owner still types every line in it.

## Rules for the whole sitting

- **A capture takes packets of any program on the Mac**, not only the lab's. So quit every other app first, and sign in to nothing personal. If an agent does its part from an app on this Mac, that one stays open: note that it did. Except in run C, packets are only counted, in memory, and never written.
- **No capture file leaves the test Mac.** What leaves it is the reports (numbers only) and the notes.
- Write no address, host name or program name from a capture into the notes, but `s3-lab`, `curl`, `networkQuality` and `mDNSResponder`.
- Never add `-I` (Wi-Fi monitor mode) to a line. The lines below do not use promiscuous mode either: `tcpdump(1)` says the `pktap` device never does.
- **Do not install ChmodBPF**, whatever Wireshark offers. It lets ordinary programs capture packets.
- **Nobody removes an interface by hand**, not the agent and not the owner. A restart at the end does it, if it can.

**A `pktap` interface that is left does not stop this sitting.** If the look after a run shows a new one named `pktap` and a number, note it and go on. In sitting 1 it did no harm that was seen, and only the runs after it can say whether each capture leaves one, whether a second one comes, or whether the first is used again. Stopping there would leave the question where it is. **Any other difference in the list of interfaces stops it.**

**Stop, write down what happened, and go to "Tidy up" if:**

- a packet of another program is in a file that was kept (delete that file first);
- the look says `other:` and a number above 0: an interface that is not `pktap` and a number came, went, or has other flags than before. These steps do not know what did it. macOS may change a wireless interface's flags by itself, and that stops the sitting all the same;
- the look prints something other than `200` twice, 10 seconds apart: the network does not answer;
- a capture still runs 5 seconds after Control-C, or after 3 minutes without it;
- macOS shows a prompt these steps do not name;
- run H shows `tcpdump` still running as root.

**To end a capture at any time:** Control-C in window A. If that does not work, close the window; as a last resort, restart the Mac.

## How long it takes

| Part | Minutes | The owner's |
|---|---|---|
| Setting up, steps 2 to 6 | 10 | 5 |
| Runs A and B: labels, on every interface | 7 | 3 |
| Run C: the lab only, with a sample | 4 | 2 |
| Runs D1 to E3, F and G: the link at full speed | 18 | 7 |
| Runs H and I: root given up | 6 | 3 |
| Wireshark | 8 | 2 |
| Tidy up, with a restart | 12 | 5 |

The owner's 27 minutes are the work of their hands, and it comes in small pieces. They start ten captures, and each needs them again within a minute or two. So **the owner cannot leave the Mac from step 2 until the password is dropped after run I, about 45 minutes.** No stretch of that is long enough to walk away. The longest ones to look away are about a minute each: runs D1, D2 and D3, which are window B's alone, and the lab's part of runs E1 to G, where `networkQuality` took 26 seconds in sitting 1 and may take 90. After run I the owner is needed when macOS asks something as Wireshark opens, and for a restart at the end if an interface was left.

If an hour has gone when run H is due, hold H and I all the same, and leave Wireshark for another day.

## Before the sitting

**1. Build the tools, on the development Mac.** Build only; do not run them there. Build the commit that was reviewed: the lead names it before the sitting. The first two lines must print that commit and nothing else. If they print a file name, the folder has changes that were not reviewed: stop.

```
git rev-parse HEAD
git status --short
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build -c release --package-path Scripts/spikes/s3-capture
cd Scripts/spikes/s3-capture/.build/release && shasum -a 256 s3-lab s3-tally
```

Write the commit and the two sums down. Copy `s3-lab`, `s3-tally` and the three files of `Samples/` to the test Mac by USB drive, into a new folder `~/s3-2`. They are not signed with a developer certificate, and need none.

## Setting up (window B unless it says otherwise)

**2. Restart the Mac (Owner)**, by the Apple menu. Sign in, open nothing but Terminal, and quit whatever opens by itself.

**3. Check the tools and the Mac.**

```
cd ~/s3-2 && shasum -a 256 s3-lab s3-tally
sw_vers
ls -l /dev/bpf0
sysctl debug.bpf_bufsize debug.bpf_maxbufsize
ifconfig -a | awk '/^[a-z]/ { print $1, $2 }' | tee interfaces-first.txt > interfaces-last.txt; grep -c '^pktap' interfaces-first.txt
```

- The sums match the ones written down. Note the macOS version and build.
- `/dev/bpf0` should be readable by root alone (`crw-------`): if not, stop, since something has changed it.
- The two numbers are, by their names, the size of a capture's buffer when no other is asked for, and the most it can be. `tcpdump` may ask for another by itself. They are only read. Note both.
- **The last line prints `0`: no `pktap` interface.** If it prints anything else, the restart did not take it away: note that, and hold no run. The line also writes the list the looks compare with: each interface's name and flags, and no address.

If `s3-lab` or `s3-tally` will not start because macOS blocks it, stop. Do not remove a quarantine attribute.

**4. Check that nothing else is in the way (Owner).** In System Settings → General → Login Items & Extensions, no network extension and no Endpoint Security extension of ours is on. Every other app is quit.

**5. Make window A ready (Owner).** The second line finds the interface that leads to the internet, for the runs on the link alone. The third checks the account name that runs H and I give up root to. These two values are all that the lines with `sudo` take from the Mac.

```
cd ~/s3-2 && zmodload zsh/datetime
unset LINK; LINK=$(route -n get default | awk '$1 == "interface:" { print $2 }'); if [[ $LINK == en<-> ]]; then typeset -r LINK; print -r -- "link $LINK"; else unset LINK; print -r -- "no link: leave out D1 to G"; fi
unset ACCOUNT; if [[ $USER == "$(id -un)" && $USER != root ]]; then typeset -r ACCOUNT=$USER; print "account checked"; else print "no account: leave out H and I"; fi
```

It should print `link en0`, or `en` and another number, and `account checked`. **The owner reads the link's value and writes it down.** Paste these lines once: after a good check the values cannot be changed in this window. They hold in this window alone: in any other window or tab, this step comes first again.

- `no link` says that the way to the internet is not a plain interface: note it, and leave out all runs from D1 to G. `no account`: leave out H and I.
- If a run's line answers `LINK: not checked` or `ACCOUNT: not checked`, `tcpdump` was not started and nothing was captured. Delete that run's empty report.

**6. The password (Owner, window A).** First, so that typing it does not take time from a run:

```
sudo -v
```

It is good for a few minutes. If a later line asks for it again, type it. No time is lost to the run, since the lab's line is pasted only when `tcpdump` says it is listening.

## The runs

Each run goes the same way:

1. **Owner, window A:** paste the run's line. After a moment `tcpdump` says it is listening. Only then go on.
2. **Window B:** paste the lab's line, and wait for the prompt.
3. **Window A:** the capture ends by itself, but for run H and most likely run C (below). Copy to the notes the lines in which `tcpdump` says how many packets it captured, received and dropped; the line of times `time` prints for it (user and system seconds); and the `ended` time. **If the line with the dropped packets is missing, note that and go on.** The run still counts, by the missing bytes in its report, and is not repeated.
4. **Window B:** look at the report's `ending` and `truth`, then `rm truth`. Both tools refuse to start while the last run's file is there. A run whose `truth` is not `read` does not count, but for H and I: note it, and go on.
5. **Window B: the look.** Once the prompt of window A is back, always the same line:

```
ifconfig -a | awk '/^[a-z]/ { print $1, $2 }' > interfaces-now.txt; diff interfaces-last.txt interfaces-now.txt | grep '^[<>]'; echo "other: $(diff interfaces-last.txt interfaces-now.txt | grep '^[<>]' | grep -vcE '^[<>] pktap[0-9]+:')"; mv interfaces-now.txt interfaces-last.txt; curl -s -o /dev/null -m 10 -w '%{http_code}\n' https://example.com/
```

It compares the interfaces, by name and flags, with those after the run before. `other: 0` and `200`, and nothing before them: note both, and go on. A line `> pktap0: …`, or with another number, together with `other: 0`, is an interface this run left:

- wait 10 seconds and paste the look again. `< pktap0: …` says that it has gone; nothing before `other: 0` says that it stays;
- if it stays, look at it once, with its own number, and note the first line: `ifconfig pktap0 | head -1`;
- then go on, as the rules above say.

Once one is left, its flags may change. The look then prints a `<` and a `>` line with its name, and `other: 0`: that is the same interface, still there, and not one more.

If the number after `other:` is above 0, stop, and note the lines before it.

If `diff` complains that `interfaces-last.txt` is missing, window B is in the wrong folder and the look says nothing, `other: 0` or not. Delete the `interfaces-last.txt` it has just made there, as a second look would not complain. Then `cd ~/s3-2`, and paste the look again.

**Every run but H is meant to end without the owner.** `s3-tally` leaves 3 seconds after the lab is done, and `tcpdump` ends at the next packet it writes. In sitting 1 it said how many packets it had dropped when it ended so, too. **If the prompt of window A is not back 5 seconds after the lab's, the owner presses Control-C once and notes that it was needed.** Run C most likely needs it, as in sitting 1: once the lab is done, no further packet passes its filter. `s3-tally` ignores Control-C, so its report is made either way.

### Run A: every interface, counted only

**First the look, once, in window B**, so that a change macOS made by itself since step 3 is not put down to run A. The rules above hold for it too.

**Owner, window A:**

```
time sudo /usr/sbin/tcpdump -i pktap,all -n -U -w - -c 200000 -s 384 | ./s3-tally --truth truth > run-a.json; print -r -- "ended $EPOCHREALTIME"
```

Window B:

```
./s3-lab known --truth truth > lab-a.json
```

**Look at the report before going on.** In `ownLabels.blocks`, `blocks` should be above 0, and `listed` equal to it. In `ownLabels.options`, for the option `first`, `named` should be near `stream.packets`. If `named` is 0, this macOS does not write what sitting 1 saw: note it. The labels are then open again, and the other runs still count.

### Run B: a second lab beside the first

The two have the same name and other process numbers. The tally is told of one only, so to it the other is a stranger that calls itself `s3-lab`.

**Owner, window A:**

```
time sudo /usr/sbin/tcpdump -i pktap,all -n -U -w - -c 200000 -s 384 | ./s3-tally --truth truth > run-b.json; print -r -- "ended $EPOCHREALTIME"
```

Window B, one line for both:

```
./s3-lab known --truth truth-beside > lab-b-beside.json & ./s3-lab known --truth truth > lab-b.json; wait
```

After it, `rm truth truth-beside`.

### Run C: the lab only, with a sample file

This is run 2 of sitting 1 again. Some of the lab's own packets were missing then, and the filter seems to have left them out. Are the same ones missing again?

**Owner, window A:**

```
time sudo /usr/sbin/tcpdump -i pktap,all -n -U -w - -c 200000 -Q "proc = 's3-lab' or eproc = 's3-lab'" | ./s3-tally --truth truth --sample sample.pcapng > run-c.json; print -r -- "ended $EPOCHREALTIME"
```

Window B:

```
./s3-lab known --truth truth > lab-c.json
```

`sample.outcome` should be `written`, and `others.packets` small. **Only packets on connections the lab wrote into its truth file go into the file. Labels, read either way, never add one.** `sample.namedOtherwise` proves nothing when it is 0: it goes by the published way, which named no program in sitting 1. Look at `wrong` of `ownTogether` in `ownLabels.groups` instead: above 0, a packet on the lab's connections has another program's label, and that is a finding. The file stays on this Mac until the Wireshark step, and is deleted after it.

### Runs D1 to E3: the link at full speed, without a capture and with one, in turn

In this order, without a longer pause than the steps need: **D1, E1, D2, E2, D3, E3.** Only the interface that leads to the internet is captured, so the lab's loopback transfer cannot fill the buffer.

- **D1, D2 and D3 have no capture**, so the owner has nothing to do in them. Window B: the run's line, then `rm truth`, then the look, so that a change that comes without a capture is not put down to the next run.
- **E1, E2 and E3 have one**, with packets cut short. They go as every run does.

Each line has a block of its own. **Paste one at a time, when its turn has come.** Of several pasted together, only the first would give a reading.

Run D1, window B:

```
./s3-lab load --truth truth > lab-d1.json
```

Run E1. **Owner, window A:**

```
time sudo /usr/sbin/tcpdump -i "pktap,${LINK:?not checked}" -n -U -w - -c 4000000 -s 384 | ./s3-tally --truth truth > run-e1.json; print -r -- "ended $EPOCHREALTIME"
```

Window B:

```
./s3-lab load --truth truth > lab-e1.json
```

Run D2, window B:

```
./s3-lab load --truth truth > lab-d2.json
```

Run E2. **Owner, window A:**

```
time sudo /usr/sbin/tcpdump -i "pktap,${LINK:?not checked}" -n -U -w - -c 4000000 -s 384 | ./s3-tally --truth truth > run-e2.json; print -r -- "ended $EPOCHREALTIME"
```

Window B:

```
./s3-lab load --truth truth > lab-e2.json
```

Run D3, window B:

```
./s3-lab load --truth truth > lab-d3.json
```

Run E3. **Owner, window A:**

```
time sudo /usr/sbin/tcpdump -i "pktap,${LINK:?not checked}" -n -U -w - -c 4000000 -s 384 | ./s3-tally --truth truth > run-e3.json; print -r -- "ended $EPOCHREALTIME"
```

Window B:

```
./s3-lab load --truth truth > lab-e3.json
```

In each `lab` report, `networkQuality.ending` should be `succeeded`. If it is not, the run gives no reading: note it, and do not repeat it.

### Run F: the same, with whole packets

One change against E: no `-s 384`. **Owner, window A:**

```
time sudo /usr/sbin/tcpdump -i "pktap,${LINK:?not checked}" -n -U -w - -c 4000000 | ./s3-tally --truth truth > run-f.json; print -r -- "ended $EPOCHREALTIME"
```

Window B:

```
./s3-lab load --truth truth > lab-f.json
```

### Run G: whole packets, and a larger buffer

One change against F: `-B 512`, a buffer of 512 KiB. That is the most a capture could have on the Mac these steps were written on, by the second number of step 3. More would mean changing a system setting, which these steps never do. If that number is smaller here, macOS gives the nearest it allows (`bpf(4)`). **Owner, window A:**

```
time sudo /usr/sbin/tcpdump -i "pktap,${LINK:?not checked}" -n -U -w - -c 4000000 -B 512 | ./s3-tally --truth truth > run-g.json; print -r -- "ended $EPOCHREALTIME"
```

Window B:

```
./s3-lab load --truth truth > lab-g.json
```

### Runs H and I: root given up, and two ways to end

These two are the last captures, since giving up root is one guess at what leaves an interface behind. No lab runs, so there is no truth file: each report's `truth` is `missing`, as it should be. For each, window B first, so that there is always a next packet. It lasts two minutes:

```
ping -i 0.2 -c 600 127.0.0.1 > /dev/null
```

**Run H ends by Control-C. Owner, window A:**

```
time sudo /usr/sbin/tcpdump -i pktap,all -n -U -w - -c 200000 -s 384 -Z "${ACCOUNT:?not checked}" | ./s3-tally --truth truth --seconds 60 > run-h.json; print -r -- "ended $EPOCHREALTIME"
```

While it runs, the owner opens Activity Monitor, finds the one row `tcpdump`, and notes whether its user is `root` or their own account. Do not note any other row. Then the owner presses Control-C once, within the minute. The report's `ending` is `streamEnded`. End `ping` with Control-C in window B, and look.

**Run I ends when its reader leaves**, as run 4 of sitting 1 did. Start `ping` again, then **Owner, window A:**

```
time sudo /usr/sbin/tcpdump -i pktap,all -n -U -w - -c 200000 -s 384 -Z "${ACCOUNT:?not checked}" | ./s3-tally --truth truth --seconds 20 > run-i.json; print -r -- "ended $EPOCHREALTIME"
```

**Do not press Control-C** unless `tcpdump` is still running 5 seconds after `run-i.json` has something in it. The report's `ending` is `timeLimit`. End `ping`, and look.

**Drop the password (Owner, window A):**

```
sudo -k
```

**7. One more look, at least two minutes after run I**, and the capture devices, which should be as in step 3:

```
ifconfig -a | awk '/^[a-z]/ { print $1, $2 }' | diff interfaces-first.txt - | grep '^[<>]' || echo same
ls -l /dev/bpf0
```

This look is against the list of step 3, so it shows every interface that is still left. Note what it prints.

## Wireshark

**8. Open four files, one after the other**, as an ordinary user: `1-label.pcapng`, `2-number.pcapng`, `3-both.pcapng`, then `sample.pcapng`. This is the first time Wireshark is opened on this Mac, so macOS may ask whether to open an app that was downloaded: the owner answers. Wireshark may say it is not allowed to capture on this Mac. That is right: leave it so, and never start a capture in it. Say no to anything it offers to install or update.

For each file, note:

- whether Wireshark shows any warning or error when it opens the file;
- how many packets it shows. The three made-up files have ten each; `sample.pcapng` has as many as `sample.packets` in `run-c.json`;
- whether a packet's details show a program's name, a process number, both or neither, and under which heading.

`sample.pcapng` holds no block of `tcpdump`'s own, and in sitting 1 its packets had no `pktap` header, so Wireshark should name no program in it. If it does, look for any name but `s3-lab`. **If there is one, delete the file, note that it happened (not the name), and stop.**

The three made-up files also settle which way of writing a program's name Wireshark shows, which M4-01 left open (`docs/decisions.md`, decision 55). Quit Wireshark.

## What the runs should show

Everything here is for one Mac and one version of macOS. A number that is off is a finding, not a fault to repair at the sitting.

**(a) What is left behind**

| What | Where to look | What it says |
|---|---|---|
| The first run after which the look shows a `pktap` interface | The looks | Runs A, B and E1 to G end when their reader leaves, C most likely by Control-C, H gives up root and ends by Control-C, I gives up root and its reader leaves. A run that needed Control-C ended by it, whatever was planned. **First after A or B:** the reader's leaving, or any capture. **First after C:** Control-C, or what else is new in that run. **First after one of E1 to G:** what is new in that run, such as capturing the link alone. E2 and E3 bring nothing new, so a first one there points to the number of captures, or to chance. **First after H:** giving up root; or Control-C, if no run before it needed that. **First after I:** that together with the reader's leaving. **None:** sitting 1's did not come again, and stays unexplained. Each is one observation, so it says where to look and proves no cause |
| One more after each run, or one in all | The looks | Whether they add up. One in all says less: once one is left, a later run that uses it again looks like one that leaves none |
| Whether it goes by itself, and whether a restart takes it | Step 7, and step 11 | |

**(b) The label.** `ownLabels` of `run-a.json` and `run-b.json`. Without the first row the others mean nothing.

| What | Where to look | Good enough |
|---|---|---|
| The option leads to a block that is there | `options`, `first`: `past`, `notHeld` and `badLength` against `carried` | All 0. If `past` is not, `foundLater` says for how many the block came after the packet. `noNumber` may be above 0 with nothing wrong: process number 0 is the system's own process, and the tally names no program by it |
| The lab, by every kind of traffic | `groups`, source `ownTogether`: `wrong`, and `tied` against `packets`, sent and received apart | 0 `wrong`, 99% `tied` |
| The programs it starts | The same, in `shortChild` (its copies) and `otherNameChild` (`curl`) | The same |
| Openings that arrive at a listening end have no label | `openingsNotNamed` of each group in `run-a.json` | A finding. Sitting 1 fits 2 in `loopbackTCP`, 40 in `shortChild` and 1 in `otherNameChild`, one for each connection taken; 1 in `pageSocket`, by the next row; and 0 in `pageNetwork` |
| What a plain socket sends has no label, and what it receives has two | `pageSocket`: `right` and `wrong` of `ownFirst` and `ownSecond`, sent and received apart | A finding. Sitting 1 fits 0 and 0 for all that is sent; for what is received, `ownFirst` all `wrong` and `ownSecond` all `right`; and `bothOptionsDiffer` of at least as many |
| A second program with the same name is told apart | `run-b.json`: `wrong` of `ownTogether` in every group; `others.labNamedOtherNumber` | 0 `wrong`, and about as many packets as the lab's own that have the label, near 2,900 |
| Name lookups can be given to the program that asked | `others.carriedForLabNameLookups`, or `others.carriedForLab` if the Mac encrypts its lookups | More than 0. How many is a finding |
| Most of `ping`'s packets have no label | In `run-h.json` and `run-i.json`: `options`, `first`: `carried` against `stream.packets` | A finding. In run 4 of sitting 1 it was 120 of 424. Why is not asked here |
| The supposed form of a block holds | `blocks.listed` against `blocks.blocks`, and `blocks.programs` | All of them. Then a name's length is known, and the product's decoder can be written from it |

**(c) Losses at the link's full speed.** For each run E1 to G: `ownLabels.load`, its `flows` and `missingBytes`, sent and received apart; and the packets `tcpdump` says it dropped. The rows need `flows` above 0. A run that says it dropped 0 packets and still misses bytes says that the missing bytes have another cause, which sitting 1's figures left open. F and G are one reading each, so what they show points somewhere and settles nothing.

| What the runs show | What it says |
|---|---|
| E1 to E3 lose nothing | This link's full speed was recorded whole three times of three, with packets cut short |
| E1 to E3 lose some | Cutting packets short is not enough, whatever F and G show |
| F loses, and E1 to E3 do not | Points to the size of what is kept |
| F loses, and G does not | Points to the larger buffer as a help with whole packets |
| F and G lose alike | Points to a buffer that does not help, **or** it was as large without `-B`: the reports cannot say which |
| F loses nothing either | Points, for run 3 of sitting 1, to the large loopback transfer beside it, which these runs leave out. It does not explain run 2, which lost packets without that transfer |

`bulk` is not seen in these runs, as it is on loopback: its `endsSeen` is 0.

**(d) The network's answers.** `networkQuality.responsivenessThousandths` of `lab-d1` to `lab-d3` against `lab-e1` to `lab-e3`, and the two speeds beside it.

- **All three with a capture are lower than all three without:** a finding. By chance alone that comes once in 20 such sittings.
- **Anything else:** no difference was shown. That does not say there is none.
- F and G give one reading each, with whole packets, as in sitting 1's low one. Note them, and conclude nothing from them alone.
- The cost, beside it: `tcpdump`'s user and system seconds over the seconds `networkQuality` took. Under a tenth of one core is good enough.

**(e) The filter, and the file.** In `run-c.json`: `pageSocket`'s packets sent (sitting 1 had none), `shortChild`'s received against `lab-c`'s 40 connections, `missingBytes`, and the drops `tcpdump` prints. Then the notes of step 8: good enough is no warning, and all the packets.

**(f) The two ways of naming a program.** `ownLabels.ways` in `run-a.json`.

- Sitting 1 had no label by the published way, so `ownOnly` is near all packets, `neither` the few without any, and the other three are 0. The two ways then cannot be compared, and that is the answer.
- If `agree` or `disagree` is above 0, there was a published label after all: `disagree` should be 0.
- There is a check inside the report. `labOptions` finds the lab's process numbers by search and not by the form that is supposed. For the option of code 32769, counted among its type from 0, its `ofOwner` should be the sum of `right` for `ownFirst` over all groups. If it is more, by no more than `foundLater`, blocks came after their packets.

## Tidy up

**9. If the sitting was stopped before the password was dropped after run I, drop it first (Owner, window A):**

```
sudo -k
```

**10.** Copy the reports (`*.json`) and the notes to the USB drive. Look through the notes once more for an address or a name that should not be there. Then delete the capture and the rest:

```
rm sample.pcapng interfaces-first.txt interfaces-last.txt
```

**11. If an interface was left, restart the Mac (Owner)**, by the Apple menu, and count once more. `0` says that the restart took it away.

```
ifconfig -l | tr ' ' '\n' | grep -c '^pktap'
```

When the reports have been read on the development Mac, delete the folder `~/s3-2`, and move Wireshark to the Trash if no third sitting needs it. Everything in the folder belongs to the owner's account: no step here needs `sudo` to undo it.

**What was not tested here** goes into the report as open: a VPN's tunnel, macOS 26, any Mac but this one, and a buffer larger than macOS allows without a change to its settings. So do four things that sitting 1 left open and this one does not answer:

- what lost packets in run 2 of sitting 1, with so little traffic. Run C repeats all three things in which that run differed from run 1, so it can show that the loss comes again, and not why;
- what the options 0x8002, 0x8004, 0x8005 and 0x800A of a packet are;
- whether an interface that is left costs anything, or lets a program see more than it could before;
- whether the 384 bytes of `-s` count the `pktap` header.
