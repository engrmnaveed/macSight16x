# Disk sources

Ticket M1-05, requirement VIT-3 in [`PRD.md`](../../product/PRD.md). The code is in `Packages/SightVitals/Sources/SightVitals/Disk/`, the tests in `Packages/SightVitals/Tests/SightVitalsTests/Disk/`. Both sources plug into the sampler framework of [`architecture.md`](../architecture.md) §6.

Measured on 4 December 2026 on one Mac: Apple silicon (M5 Pro), macOS 27.2.1, one internal SSD, no external drive attached, release build, other work (including builds) running at the same time. Figures are from one machine on one day: treat them as sizes, not constants. **Verify** marks what was not tested here.

## 1. Two sources

| Source | Reads | Rule | CPU per read |
|---|---|---|---|
| `disk.space` (`DiskSpaceSource`) | Space on each mounted volume | Every 10 s while watched, every 60 s otherwise | 6.9 ms per local volume |
| `disk.io` (`DiskIOSource`) | Bytes read and written by each drive | Standard: every 1 s while watched, every 5 s otherwise | 0.07 ms for every drive |

Space changes slowly and costs a hundred times more to read than drive activity, which changes fast and is cheap. At the standard rule, space alone would take 0.69% of a core for one volume, most of what NFR-1 allows the whole app. Split, each reads at the pace its figures need (§6).

## 2. Metrics

Every figure is a `Double`. Coverage is `exact` for every metric: a reading the system did not give this time is `.unknown(.notReported)`, never zero.

| Name | Unit | Instance | Meaning | From |
|---|---|---|---|---|
| `disk.space.total` | bytes | volume | Capacity. On APFS, the whole container's, shared by its volumes | `URLResourceKey.volumeTotalCapacityKey` |
| `disk.space.free` | bytes | volume | Space that can be written now without the system freeing anything. What `df` calls available | `volumeAvailableCapacityKey` |
| `disk.space.available` | bytes | volume | Space available for files a person keeps, as Finder shows it. Counts what the system would free on demand | `volumeAvailableCapacityForImportantUsageKey` |
| `disk.space.used` | bytes | volume | `total − free` (§3) | Worked out |
| `disk.io.read.rate` | bytes per second | none | Read by every counted drive, together (§4) | Worked out |
| `disk.io.write.rate` | bytes per second | none | Written to every counted drive, together | Worked out |
| `disk.io.drive.read.rate` | bytes per second | drive | Read by one drive since the previous read | Counter change ÷ `continuousElapsed` |
| `disk.io.drive.write.rate` | bytes per second | drive | Written to one drive since the previous read | Counter change ÷ `continuousElapsed` |
| `disk.io.drive.read` | bytes | drive | Read by one drive since its driver started | `kIOBlockStorageDriverStatisticsBytesReadKey` |
| `disk.io.drive.write` | bytes | drive | Written to one drive since its driver started | `kIOBlockStorageDriverStatisticsBytesWrittenKey` |

Names carry no unit: a byte counter is the bare quantity, and its rate adds `.rate`.

The resource keys are documented on `URLResourceKey` in Apple's Foundation documentation; the Finder figure's meaning is in Apple's article "Checking Volume Storage Capacity". The statistics keys are in the public header `IOKit/storage/IOBlockStorageDriver.h`.

Facts that are not numbers changing over time are read on request: `DiskSpaceSource.volumes()` returns a `DiskVolume` for each volume (its instance, name, and whether it is the startup volume, internal, removable or local), and `DiskIOSource.drives()` returns a `DiskDrive` for each drive (its BSD name, its location from "Physical Interconnect Location" in `IOKit/storage/IOStorageProtocolCharacteristics.h`, and whether it is virtual). Since M1-20 the sampler keeps them as `DiskSpaceFacts` and `DiskIOFacts` (`VitalsProvider.facts(_:)`), with the volumes in the order of their instances' text (the UUID, or where the volume is mounted) and the drives in the order of their BSD names' text, whatever order the system listed them in. Each source says they changed when its read lists a different set of volumes or drives, or a volume renamed, but not the same ones in another order. `disk.space` compares with what its last read or facts read listed, so a volume that a facts read has already listed is no change at the next read. For `disk.space` that is also within a second of a disk or volume event, since M1-21 (§9); `disk.io` notices at its next read. Listing volumes for facts goes through the same off-pool reader as a read.

## 3. Volumes

**Which.** The kernel's table of mounts, `getfsstat(2)` with `MNT_NOWAIT`, which hands back what the kernel already holds and asks no file system anything. Mounts marked `MNT_DONTBROWSE` are left out: the system's helper volumes (Preboot, VM, Update, Recovery, the data volume) and simulator runtimes, so the startup disk appears once, as the volume Finder shows. A local volume whose root is hidden is left out too, as Finder leaves it out. On the measured Mac the table had 14 mounts and the list one volume. If the table cannot be read, the read fails (`SampleFailure.readFailed`, a gap), rather than returning no volumes.

`FileManager.mountedVolumeURLs` with `.skipHiddenVolumes`, used before the review, is not used: to decide what is hidden it reads each browsable volume's root, so it reaches a network share before anything can check that the share is not local.

**Instance.** A volume's file-system UUID (`volumeUUIDStringKey`, parsed and written back in its usual form), as an `ObservedString`. A volume keeps its UUID wherever and however often it is mounted, so:

- two volumes with the same name (`/Volumes/Backup` and `/Volumes/Backup 1`) stay apart;
- a drive unplugged and another with the same name plugged in do not share a history, as they would if the instance were the mount path;
- a volume that comes back under another path keeps its history.

A volume with no UUID is known by its mount path instead. When two mounted volumes share a UUID (a copied disk image, for instance), the one that held the UUID at the previous read keeps it and the newcomer is known by its mount path, so the history of the volume already known does not split; if both appear at once, both are known by their paths. When one of them goes, the other is the only volume with the UUID and takes it. Mount paths begin with `/` and UUIDs never do, so the two cannot collide; if two instances still came out the same, the second volume is left out rather than mixed into the first. **Verify**: that the startup volume's UUID stays the same across macOS updates, so its long-term history does not split at an update.

**A volume that is not local is listed, and nothing else.** Whether a volume is local is the kernel's `MNT_LOCAL` flag in the same table (`DiskVolume.isLocal`). Not local usually means a network share, but not always (an automounter map, some FUSE file systems). Such a volume gets no call at all: its name is the last part of its mount path, built with no I/O, and its space is not read. Reading a stale network mount can block for minutes (a hard NFS mount, for ever), and its space is the server's, not this Mac's. A local volume mounted at or under the path of a mount that is not local, or stacked on the same path (a disk image mounted at `/Volumes/Share/image` while `/Volumes/Share` is a network share), is left out altogether: looking its path up goes through the share, so asking it anything could wait on the share's server. Paths are compared by whole components, from the table alone. **Verify**: the comparison is byte for byte. Whether the kernel normalizes case and Unicode in the mount paths it lists was not checked; if a share's path and a volume's path differ only in case or in Unicode form, the volume is read as before.

**Proof that no call reaches a volume that is not local.** A throwaway program linked against the package, with a library loaded into it that interposed every file-system entry point that names a file: by path (`getattrlist`, `getattrlistat`, `stat`, `lstat`, `fstatat`, `statfs`, `access`, `faccessat`, `getxattr`, `fsctl`, `pathconf`, `open`, `openat`) or by an open file descriptor (`fgetattrlist`, `getattrlistbulk`, `fstatfs`, `ffsctl`) and printed the path of each call (for a descriptor, the path it refers to). After a warm-up, the calls each read made:

| Read | Calls that reached a mount |
|---|---|
| The table of mounts alone (`VolumeReader.mounts()`) | None at all |
| Volume facts (`volumes()`) | Only `/`: three `getattrlist`, one `stat` |
| Space (`sample`) | Only `/` and, for the Finder figure, the system's own data volume in the same container (`/System/Volumes/Data`) |
| Before the review: `mountedVolumeURLs` with `.skipHiddenVolumes`, listing only | `getattrlist` on `/`, before any check of whether it is local |

Two more calls in every run, the old listing's too, looked at the home folder and the program's own folder: Foundation's start-up, on the startup disk. The only mount on that Mac that was not local, an automounter map, was reached by none of them. No network share was mounted, so the not-local branch is shown by a test instead: `VolumeReaderTests` gives the reader a table with a browsable network share and records every volume it asks about; the share is never asked.

**Reads take turns, and a stuck one holds one thread and nothing more.** Every read runs on the space source's own serial queue, off the shared cooperative pool (`OffPoolReader`, which is part of the framework since M1-20: the battery and power sources and the network source's request to System Configuration read through readers of their own). A read that overlaps another, such as a request for volumes during a sample, waits its turn and succeeds. The limit below applies to each read in turn, not to a caller's whole wait: a caller behind several healthy reads can wait up to a second for each of them. A read that has run longer than the reader's patience, one second, is overdue: every caller waiting behind it is let go with a failed read (`SampleFailure.readFailed`), every new caller fails at once until it ends, and their reads never run. A caller whose task is cancelled returns at once, whether its read has begun or not, so the sampler can stop and start again. A read that has begun cannot be stopped: if a local volume stops answering, its read stays stuck on the queue. After fifteen waking seconds the sampler cancels the sample. The reader drops the late result. Both a timeout and a refused sample leave a gap for `disk.space` through the time observed so far. The gap is `sourceFailed` while awake and `notRunning` if sleep occurred or could not be ruled out during that stretch (architecture §6.3). At most one thread is ever held, and the line behind a read cannot grow once it is overdue. `disk.io` keeps its schedule throughout.

**Why one second.** A read of the space on every local volume took 6.8 ms at the median and 22 ms at the longest on a quiet Mac, and 33 ms at the longest under heavy load (§6); a request for volumes, under 0.1 ms. A second is thirty times the longest read seen, so reads that only overlap never come near it, and it is shorter than the space source's ten-second interval, so a sample waiting behind a stuck read gives up before the next one is due. A read still running after a second is stuck, or waiting on hardware, such as an external hard disk spinning up; a caller that gives up then can try again. The patience belongs to `OffPoolReader` (`standardPatience`), not to the disk source.

**No timer unless someone waits.** A read with nobody waiting behind it sets no timer. The reader checks the age of the read running whenever a caller joins, and sets one cancellable timer for it only when the first caller starts waiting behind it; the timer is cancelled as soon as the read ends or the last caller stops waiting. Before this, every read set a timer that fired a second later whatever happened, off the sampler's one-second grid, and kept the reader in memory until it fired. Measured with `SIGHT_MEASURE=offpool` (now in `OffPoolReaderCostTests`), interrupt wakeups of the test process over twelve pauses of two seconds, with no read and with one quick read before each pause:

| Reader | No read | One read before each pause | Added by the reads |
|---|---|---|---|
| Before (a timer for every read) | 13 | 25 | 12 |
| After (a timer only while someone waits), two runs | 13, 13 | 12, 12 | none |

And 200,000 quick reads one after another, at a patience of an hour: the process's physical footprint grew by 83.9 MB before (one pending timer per read) and by 0.1 to 0.2 MB after.

Measured again when the reader moved into the framework (M1-20), with a third run for reads that overlap, where the reader sets its timer and cancels it: 13 wakeups with no read, 13 with one read before each pause, 12 with two overlapping reads before each pause; the footprint grew by 0.1 MB or less over 200,000 reads. A read that does nothing costs 8.4 µs of CPU through the reader and 7.4 µs on a bare queue resumed by a continuation, the hand-off between threads included in both.

**Stress.** A gated test (`OffPoolReaderStressTests`, `SIGHT_STRESS=offpool`) makes 200,000 calls, a thousand at a time, with one in eight cancelled at a random moment, one read in 200 slower than the patience and one in 200 failing. It checks that reads never overlap, that every caller returns exactly once with its own result, and that no caller is left in line. It also checks that no timer is left once the reads are done. After the timer change it passed with a patience of 2 ms (38,000 to 43,700 calls succeeded; most of the rest were let go behind overdue reads) and of 1,000 ms (about 174,000 succeeded; every failure was a cancel or a read made to fail), and again under the thread sanitizer at both, with no report.

**Limit.** A disk image is a local volume even when its file lives on a network share. If it is mounted outside the share's path and is browsable, it is read like any local volume, and a dead server can leave that read stuck as above.

**Used** is `total − free`, in whole bytes. It is what is taken now: on APFS that includes the other volumes in the same container (the system volume, the data volume, the VM volume) and purgeable files. So `used + free = total` always holds. It is not the same as `df`'s "Used" column, which counts one volume's own blocks (§5.1). It is unknown when either figure is, or when `free` is more than `total`.

**Free and available differ by purgeable space.** `free` is space that can be written this moment. `available` (the Finder figure) adds what the system would free when a person needs it: purgeable files, caches it can rebuild, and local snapshots. On the measured Mac it was 12.5 GB more than `free` (§5.1). A screen that says "free" should say which one it shows. **The screens show `available`** (decided in M1-12): the Glance disk tile and the disk dropdown say "free" for the Finder figure, since Finder is what a person checks it against.

## 4. Drive activity

**Per drive, not per volume.** The system counts bytes at the drive: the block storage driver of `IOKit/storage/IOBlockStorageDriver.h`. The volumes of an APFS container share one drive, so no figure here belongs to a volume. Which volumes are on which drive is not worked out yet (§8).

**Which drives.** Every `IOBlockStorageDriver` in the I/O registry that presents whole-disk media (`IOMedia` with `Whole` true, `IOKit/storage/IOMedia.h`). A driver with no media, such as an empty card reader, has nothing to count and is left out. On the measured Mac there were four drivers: the internal SSD, an empty card reader, and two disk images (simulator runtimes).

**A walk that changes under it.** If a drive comes or goes while the list of drivers is being walked, the registry marks the walk invalid, and it may have missed or repeated a drive. The walk is then repeated from the start, up to three times. A read that still fails is passing: the source stays available (when asked for its capabilities as well as later), and the next read tries again. The sampler never reads an unavailable source again by itself, so a disk image attached while the app starts must not leave `disk.io` dead.

**Instance.** The BSD name of the drive's whole-disk media (`kIOBSDNameKey`, `IOKit/IOBSD.h`), such as `disk0`, as `iostat` and `diskutil` show it; checked to be 1 to 32 ASCII letters and digits. The system may give the name to another drive once one is gone, so the snapshot also keeps the driver's registry entry ID: when it changes under the same name, the new drive's rate starts unknown rather than as a jump.

**Rates** are a counter's change since the previous read divided by the context's `continuousElapsed`. A rate is unknown on the first read; when something came between two reads; when the drive was not there before or is another drive under the same name; and when a counter is missing or went backwards. A wrapped 64-bit counter reads as one that went backwards. Counters are subtracted as whole numbers before they become `Double`.

**The total** sums the drives counted in it: every drive that does not say it is virtual. A disk image or RAM disk reports "Virtual Interface" as its "Physical Interconnect" (`kIOPropertyPhysicalInterconnectTypeVirtual`). Disk images are left out because reading one also reads the drive that holds the image file, so counting both would count those bytes twice. A drive that does not report its interconnect is counted. The total is known only when the same counted drives were there at both reads and every one of their rates is known; a counted drive that comes or goes makes it unknown for one read. With no counted drive it is unknown, not zero.

There is no machine total of the byte counters: their sum drops when a drive is detached, and a consumer that turned it into a rate would be wrong.

## 5. Checked against the system

### 5.1 Space and `df -k`

The startup volume, read by the source and by `df -k /` a moment apart, in 1024-byte blocks:

| Figure | Sight | `df -k` | Note |
|---|---|---|---|
| Total | 1,948,404,040 | 1,948,404,040 (1024-blocks) | Equal |
| Free | 941,213,744 | 941,213,720 (Available) | 24 KiB apart, read a moment apart on a busy Mac |
| Available, as Finder shows it | 953,408,850 | — | 12,195,106 more than free (12.5 GB): purgeable space |
| Used | 1,007,190,296 | 13,438,212 (Used) | `df` counts the system volume's own blocks; Sight counts the whole container (§3) |

Free agrees with `df`. The Finder figure is larger by the purgeable space, as its documentation says it is.

### 5.2 Rates and `iostat`

A file of known size, written and then read back past the file cache (`F_NOCACHE`) in a temporary folder the test created and removed, at a steady 300 MiB a second for ten seconds each way. `iostat -d -w 1 disk0` ran at the same time; both printed once a second, about a tenth of a second apart. `iostat` shows reads and writes together, so Sight's figure here is read plus write for the internal SSD. Other activity on the Mac shows in both.

| Second | Writing: Sight (MiB/s) | Writing: `iostat` (MB/s) | Reading: Sight (MiB/s) | Reading: `iostat` (MB/s) |
|---|---|---|---|---|
| 1 | 327.9 | 322.09 | 300.3 | 298.97 |
| 2 | 347.0 | 344.21 | 329.7 | 324.16 |
| 3 | 317.5 | 319.66 | 320.9 | 326.01 |
| 4 | 307.3 | 307.48 | 339.3 | 328.74 |
| 5 | 323.1 | 318.08 | 308.7 | 322.02 |
| 6 | 299.9 | 306.08 | 317.9 | 316.14 |
| 7 | 340.0 | 341.10 | | |
| 8 | 318.6 | 321.50 | | |
| 9 | 337.2 | 329.07 | | |
| **Mean** | **324.3** | **323.3** | **319.5** | **319.3** |

- The means agree within 0.3%; single seconds within 4.1%, the rest of the difference being where each tool's second begins.
- `iostat`'s "MB" is 1,048,576 bytes: with a million it would sit 4.9% above Sight's MiB in every row. Its manual page says only "megabytes".
- Sight's read rate alone during the read was 298.3 to 303.3 MiB/s, the pace the test set. The writes were 300 MiB/s from the test and about 24 MiB/s from the rest of the Mac.

## 6. Cost

CPU time of the test process (`proc_pid_rusage`), divided by the number of reads; wall times per read. Release build.

| Read | Reads | CPU per read | Wall median | Wall 90th percentile | Longest |
|---|---|---|---|---|---|
| Space, every local volume (one here) | 300 | 6.864 ms | 6.845 ms | 7.027 ms | 21.855 ms |
| Volume facts only (`volumes()`) | 3,000 | 0.031 ms | 0.031 ms | 0.033 ms | 0.066 ms |
| Drive statistics, every driver (four here) | 3,000 | 0.067 ms | 0.064 ms | 0.075 ms | 0.440 ms |
| Drive readings from two snapshots (no system calls) | 30,000 | 0.003 ms | 0.003 ms | 0.003 ms | 0.107 ms |

These figures are from the reader before the review, which listed volumes with `mountedVolumeURLs`. The reader after it (§3) was measured twice more, on a Mac under heavy load (load average 35 to 68 on 15 cores). The first of those runs:

| Read | Reads | CPU per read | Wall median | Wall 90th percentile | Longest |
|---|---|---|---|---|---|
| Space, every local volume (one here) | 300 | 11.751 ms | 16.398 ms | 24.681 ms | 33.136 ms |
| Volume facts only (`volumes()`) | 3,000 | 0.050 ms | 0.048 ms | 0.054 ms | 12.045 ms |
| Drive statistics, every driver (four here) | 3,000 | 0.115 ms | 0.109 ms | 0.126 ms | 11.384 ms |
| Drive readings from two snapshots (no system calls) | 30,000 | 0.005 ms | 0.005 ms | 0.006 ms | 8.320 ms |

The second gave the same CPU and median figures within 2% (its longest space read: 32.397 ms). Every row rose by the same factor of about 1.7, the drive read and the pure function too, though their code did not change; measured against them, the new listing costs what the old one did. The longest space read under load, 33 ms, is the figure §3 sets the reader's patience against.

- **The Finder figure is nearly all of the space read.** Total and free alone cost 0.014 ms; the Finder figure 6.8 ms, about 92% of it kernel time (300 reads: 0.15 s user, 1.82 s system). The system's purgeable-space daemon gained 10 ms of CPU over those 300 reads, so the work is in the reading process.
- **Space** at its rule: 0.069% of a core per local volume while watched (every 10 s), 0.011% otherwise (every 60 s). Each further local volume is assumed to add as much; **Verify** with an external drive attached.
- **Drive activity** at the standard rule: 0.0067% of a core while watched, 0.0013% otherwise. A read takes well under a millisecond, so it runs where it is called, on the cooperative pool. A space read runs on the source's own queue (§3).

To reproduce:

```
SIGHT_MEASURE=disk swift test -c release -Xswiftc -enable-testing \
    --package-path Packages/SightVitals --filter DiskCostTests
SIGHT_MEASURE=disk-write swift test -c release -Xswiftc -enable-testing \
    --package-path Packages/SightVitals --filter DiskCostTests   # with iostat -d -w 1 running beside it
SIGHT_MEASURE=offpool swift test -c release -Xswiftc -enable-testing \
    --package-path Packages/SightVitals --filter OffPoolReaderCostTests   # the reader of §3, about 90 seconds
```

The second writes 3,000 MiB to a temporary folder and removes it; `SIGHT_MEASURE_MEGABYTES` and `SIGHT_MEASURE_PACE` change the size and the pace.

## 7. Health (S.M.A.R.T.): not built, waiting on a decision

NVMe drives report health through IOKit's NVMe SMART plug-in, declared in the public SDK header `IOKit/storage/nvme/NVMeSMARTLibExternal.h`. On the measured Mac the internal SSD's block storage device says `NVMe SMART Capable` and lists the plug-in. Opened as an ordinary process, without root or an entitlement, it answered: 3.4 ms to open the plug-in, 0.13 ms per read. The 512-byte log it returns holds a "Critical Warning" byte whose bits the NVMe specification defines (spare space below its threshold, temperature out of range, reliability degraded, media read-only, backup memory failed). Zero is the plain verdict "no warning"; anything else is a failing drive. It read zero here, and `diskutil info` showed "SMART Status: Verified" for the same drive. The same log has the spare space left, the share of rated life used, the temperature and the power-on hours.

It is not built because Swift cannot reach it as things stand: the header is not in IOKit's Swift module map, so `import IOKit` does not see its types. Two ways in:

1. A system-library target in `SightVitals` whose module map includes the SDK header: a new folder and a change to `Package.swift`, no code of our own outside Swift.
2. Hand-written copies of the plug-in's function table and data layout in Swift. Rejected: nothing would check them against the header.

**Needs a decision**: whether to add the module target (1). With it, health would be a state metric, `disk.health` per drive (0 no warning, 1 warning), read on a slow rule, with the plug-in opened once per drive and kept.

ATA drives have their own plug-in (`IOKit/storage/ata/ATASMARTLib.h`, which is in the module map). The internal drives of Apple silicon Macs are NVMe, and USB enclosures rarely pass S.M.A.R.T. through, so it is left out.

## 8. Left out, and why

| What | Why |
|---|---|
| Space on volumes that are not local | Reading a stale network mount can block; the space is the server's (§3) |
| Health | Needs a module target (§7) |
| Activity per volume | The system counts at the drive. Mapping volumes to drives (walking the registry from a volume's BSD device to its drive) is possible with documented calls; no screen needs it yet |
| Operations per second, latency, errors | In the same statistics dictionary; VIT-3 does not ask for them. Cheap to add |
| A machine total of the byte counters | Drops when a drive is detached (§4) |
| Top consumers by I/O | Per-process figures belong to the per-process sampler (M1-08) |

## 9. Volumes that come and go (M1-21)

`disk.space` asks for a read at the next whole second and for its facts, in one note (`readSoonWithFacts()`), whenever DiskArbitration says a disk appeared or disappeared, or a volume was mounted, unmounted or renamed. Without it a new volume would wait for the source's next slot: up to ten seconds while watched, a minute otherwise (§1). The sampler takes the read and the facts together, and reads the facts in the pass that takes the note: at once, unless it has already looked for notes or read this source's facts in that second, and then at the next whole second, with the read (`../architecture.md` §6.3). The read at the next whole second publishes the volume's space.

| Call | Header | Used for |
|---|---|---|
| `DASessionCreate`, `DASessionSetDispatchQueue` | `DiskArbitration/DASession.h` | One session for each source, scheduled on a serial utility queue that every session shares; passing no queue unschedules it |
| `DARegisterDiskAppearedCallback`, `DARegisterDiskDisappearedCallback` | `DiskArbitration/DiskArbitration.h` | Every disk (no match dictionary): a share or an image that arrives already mounted, a volume yanked |
| `DARegisterDiskDescriptionChangedCallback` | same | Every disk, watching `kDADiskDescriptionVolumePathKey` (mounted, unmounted) and `kDADiskDescriptionVolumeNameKey` (renamed), from `DiskArbitration/DADisk.h` |
| `DAUnregisterCallback` | same | Each of the three, when the source goes |

**A callback looks at nothing.** It is handed the disk, and for a change the keys that changed; it reads neither, so no description, name, path or identifier of a disk is copied, kept or logged. It calls the run's requests and returns (`VolumeWatcher`, rule 16 in [README.md](README.md)). The source reads the volumes itself, as at any read (§3).

**Start and stop.** The source starts watching the first time the sampler connects it, as battery and power do. Creating the session and registering its callbacks talk to the system's disk arbitration daemon, so they are queued on the session's queue and `connect` never waits for them; every later call to DiskArbitration is made on that queue too, and the callbacks come on it, one at a time. When the source goes, the watch is stopped: the callbacks' context is emptied at once, then the three callbacks are unregistered, the session is unscheduled and released, on its queue. A callback that took the handler just before the context was emptied may still make its call after the stop has returned; the handler only leaves a note for the run, so nothing depends on it not coming.

**The callbacks' context is kept for the life of the process.** DiskArbitration takes it as a bare pointer, and its headers promise nothing about a callback after a session is unregistered or unscheduled. So it is never freed: when the watch stops it is emptied, and a callback that comes late finds nothing and does nothing. What stays is one small object for each session ever made, a lock and an empty slot, a few dozen bytes; the app makes one session, with its one `disk.space` source.

**A storm**, such as thirty disk images mounted at once, is read at most once a second, with the facts read at most once a second, and wakes the sampler at most once a second, or once more in a second for an answer that comes late (`../architecture.md` §6.3). At 6.9 ms of CPU per local volume (§6), a read a second for every second of a storm is the most it can cost.

**A refusal.** `DASessionCreate` returning no session is the only refusal the interface reports; the `DARegister` calls return nothing. It is logged once, in fixed words with nothing observed in them, and the source reads on its own slots, as before M1-21.

**`disk.io` gets no watcher.** It reads every five seconds, or every second while watched, and sees drives come and go itself (§4).

**Tests** use a stand-in for DiskArbitration that they fire by hand (`VolumeWatcherTests`), and sessions whose opening the test refuses or that are never started (`VolumeEventsSessionTests`): a refused session calls no handler, reports the refusal once and leaves the source reading on its own slots, and a stop empties the context before it returns. A test checks that the source made with no arguments, as the app makes it, watches DiskArbitration's events, without connecting it. No session with the system is opened, and nothing is mounted or ejected on the Mac running them. A real session is opened only by the measurement in `../architecture.md` §6.5, so that each of the three callbacks is unregistered when the watch stops is checked by no test.

**The watched keys are this code's choice.** A change of a volume's path (mounted, unmounted) or of its name (renamed) is what the source needs, so it watches those two keys, which `DADisk.h` declares as constants. The header also declares ready-made sets for watching a volume's path and its name, `kDADiskDescriptionWatchVolumePath` and `kDADiskDescriptionWatchVolumeName`, without saying what they hold. They are not used: they are mutable globals, which Swift 6 does not let code read safely. What was observed of them, on macOS 27.2.1 only, from a throwaway program that created one session and read them: both were empty (a null pointer) until the process had created its first session, and after it each held one key, the path key and the name key. Nothing in the source depends on that, and it may differ on another release.

**A new session calls back for the disks already there**, which the header does not say: 30 callbacks within four milliseconds of opening, and none in the minute after (`../architecture.md` §6.5). A burst that fits within one whole second of the run, as that one did, costs at most one read and one facts read more than the run's first, at the next whole second; one that spread over more seconds could cost one more of each for every further second it touched.

**Verify** on the test Mac ([README.md](README.md), "To verify", V4 to V7): that a disk image, a USB volume and a network share mounted, renamed and ejected are read within a second, and which of them gives no callback at all; and that thirty disk images mounted at once cost a read and a wakeup a second at most.

