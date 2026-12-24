# Destinations: naming where a connection goes

How 16x Sight turns a host name into a service and a category ("GitHub, code hosting"). Ticket M2-09. This document describes the parts that exist today and grows as the ticket's pull requests land.

**Status:** `SightNet` reads the bundled public suffix list (§1), works out registrable domains (§3), says from an address alone whether a connection stays on this Mac (§4), and reads a knowledge base of services (`destinations.json`, schema 1) and looks a host or an address up in it (§6). The one rule host names are read by (§2) is `HostName` in `SightCore`, which the policy, the registry and the name parsers use too. Nothing in the app calls this code yet. The app ships neither file yet, and there is no `destinations.json` in the repository: its first entries come in later pull requests of M2-09, each with its sources, and the choice of a signed refreshed copy (architecture §11.1) takes the kind `destinations` in another.

## 1. The public suffix list

### 1.1 What it is, and what Sight needs it for

The public suffix list is a list of the endings under which people and companies register names: `com`, `co.uk`, and also endings such as `github.io`, under which each customer of a service gets a name of their own. It is maintained in the open and published at <https://publicsuffix.org/>.

Sight needs it for two things:

- **Grouping hosts that no entry names.** For a host such as `cdn7.static.shop.example.co.uk`, the list says that `co.uk` is a public suffix, so the registrable domain is `example.co.uk`. Sight can then show the hosts of one owner together and say "Owner not known" once, instead of once per host.
- **Refusing an entry that claims too much.** The knowledge base may not list a public suffix as one service's domain. If it listed `github.io` as GitHub's, every customer's page there would be named as GitHub. The policy's compiler applies the same rule, under both sections of the list, to every new domain entry a person saves, except one that stops (a Never entry or a Stop rule may name a suffix, to stop everything under it), and to the knowledge base's domains it is given. An entry that was saved before a newer list named its suffix is not refused: it is left out of the table if it lets connections through, and otherwise stays as it was. A list that was refused or not read never counts as "not a suffix" (`policy-engine.md` §8.2, §8.3). The compiler also uses the list to hold what each actor has already reached by registrable domain.

It answers one question, where a registrable name starts. It does not say who owns a name or whether a destination is safe, and Sight does not use it for either.

### 1.2 The bundled file

`Resources/Registry/public_suffix_list.dat` is the publisher's file, byte for byte. It is never edited, reformatted or trimmed.

| Fact | Value |
|---|---|
| Source | `https://publicsuffix.org/list/public_suffix_list.dat`, the only place the publisher asks it to be fetched from |
| Fetched | 10 December 2026 |
| Version line in the file | `2026-12-08_20-45-04_UTC` |
| Commit line in the file | `46320cb23b6d1c992705ca025e47ff1ec3e2e3a5` |
| SHA-256 | `722081d75d499e0dda094d86342f7456bef8fac92585ce8c69d34d3ef39ca3fc` |
| Size | 350,869 bytes, 17,090 lines |
| Rules (lines that are neither empty nor a comment) | 10,575 |
| Longest line | 155 bytes |

What was checked on this copy: it is UTF-8 with no byte order mark, its lines end with a line feed only, and it holds no carriage return or NUL byte. The four section markers appear once each, in this order: `// ===BEGIN ICANN DOMAINS===`, `// ===END ICANN DOMAINS===`, `// ===BEGIN PRIVATE DOMAINS===`, `// ===END PRIVATE DOMAINS===`.

`.gitattributes` marks the file `-text`, so git never changes its line endings. To check a checkout against the table:

```
shasum -a 256 Resources/Registry/public_suffix_list.dat
```

### 1.3 License

The file is under the Mozilla Public License 2.0, as its own header says. Everything else in this repository is Apache-2.0, and third-party material is otherwise permissively licensed. This one data file is a named exception (`../decisions.md`, 45): it is bundled unmodified, its header stays in it, and `NOTICE` records its source, version and digest. No MPL-licensed code is used: the code that reads the list is written for this project from the publisher's description of the format.

### 1.4 How Sight reads it

`PublicSuffixList` in `SightNet`, from `Packages/SightNet/Sources/SightNet/Domains/`. The rules are stated here so the file and the code can be reviewed against the same text. The format comes from the publisher's own pages only (publicsuffix.org and the list's Format page); no implementation of the list or of Punycode was read.

- **Nothing fetches it at run time.** The app makes no network call for it (hard rule 6). A newer list reaches people with a newer release.
- **The digest comes first.** `PublicSuffixList(bundled:sha256:)` takes the file's bytes and the SHA-256 digest of those same bytes, and refuses the list unless the digest is the one compiled in (`bundledSHA256`, beside the version and commit lines in `PublicSuffixList+Bundled.swift`). `SightNet` imports nothing that computes a digest, so the code that reads the file works it out, as it does for the agent registry.
- **It is untrusted input even so**, like every data file: one loop over bytes, no pattern and no recursion, and every limit checked before the memory it bounds is taken.

| Limit | Value | Bundled copy |
|---|---|---|
| File (checked before anything else) | 1 MiB (1,048,576 bytes) | 350,869 bytes |
| Lines, a last line with no line feed included | 65,536 | 17,090 |
| Bytes in a line, its line feed not counted | 1,024 | 155 |
| Rules | 32,768 | 10,575 |
| Bytes in a label once encoded, `xn--` included | 63 | |
| Bytes in a rule once encoded, its `!` not counted and a wildcard's `*.` counted | 253 | |

- **Anything off refuses the whole list**, with one fixed case of `PublicSuffixRefusal` that carries nothing from the file. No rule is dropped or repaired.
  - The file: larger than the limit; a byte order mark; a line that is not UTF-8 (overlong forms, surrogates and code points past U+10FFFF included); a control byte other than a tab (a carriage return, NUL or delete among them); too many lines; a line too long.
  - Lines: a comment starts with `//`; a line that is empty or only spaces and tabs holds no rule; a rule is the text before the first space or tab, and the rest of its line is ignored; a line that starts with a space or tab and has more on it is refused, since its rule would be empty.
  - Sections: the four markers (§1.2) each a whole line, once each, in order; a rule outside both sections is refused.
  - A rule: an ASCII capital; an empty label; an ASCII byte other than lower-case letters, digits and `-` (so `_`, `/` and `:` are refused); a `*` that is not the whole leftmost label, or is the whole rule; a `!` anywhere but first, with a `*`, or leaving no label once its leftmost label is removed; a label already in Punycode (`xn--`), since the list writes such labels in Unicode; a label or a rule past its limit once encoded.
  - Rules against each other: a rule twice, in one section or across both, or as a plain rule and an exception; an exception without its wildcard in its own section; an exception under another exception, since the Format page does not say which of two matching exceptions prevails.
- **Names with a public suffix beneath them are marked once, at load,** for the knowledge base (§6.1): every name above a plain rule or an exception, and every wildcard's base and every name above that, in either section. The mark sits in the same table as the rules, on a slice of the rule's own bytes, so no byte is copied, and asking is one lookup (`publicSuffix(beneath:)`, public since M3-20, for the knowledge base's reader and the decision table's compiler), which answers `.present`, `.absent` or `.notKnown` (M2-24). The walk up from a rule stops at the first name already marked, since every name above it was marked with it, so each name is marked once. No lookup of a registrable domain takes notice of the mark. A list that was refused or not read marks nothing and answers `.notKnown` for every name, never `.absent`, as a registrable domain is `.notKnown` (§3); the knowledge base then checks nothing (§6.5).
- **Unicode labels are encoded once, at load,** by our own RFC 3492 encoder (`Punycode`), written from the RFC's prose with every overflow checked and its output bounded. There is no decoder. Each encoded label gets the `xn--` prefix, the form observed host names arrive in.
- **No Unicode tables at run time.** Whether the list's Unicode labels are NFC, lower case, and made only of letters, marks, digits and hyphens is checked by a test on the bundled file, not by the app, so the same bytes give the same rules on every macOS. The same test target checks the encoder against the publisher's own notes of the Punycode form above 167 of the list's internationalized rules. So the reader itself would read a list with a Unicode space (such as U+00A0) or an upper-case Unicode letter in a rule: the rule is encoded as it stands, and no observed name, which arrives in lower-case A-labels, can match it. The test on the bundled file is what keeps such a list out.
- **A refused list does not stop the app.** Services are still named from the knowledge base, though every such match is then shared, because no domain could be checked (§6.5); registrable domains are then `.notKnown`, and are shown as unknown, never as none. `PublicSuffixList.notRead` stands for a file that could not be read at all, with the same effect.

### 1.5 Updating the file

Done by a pull request, before a release:

1. Fetch the file from the one source above. Do not take it from a mirror, a package or another project.
2. Replace `Resources/Registry/public_suffix_list.dat` with it. Do not edit it.
3. Update the table in §1.2 and the entry in `NOTICE`: version, commit, SHA-256, size and counts.
4. Update `bundledSHA256`, `bundledVersion` and `bundledCommit` in `Packages/SightNet/Sources/SightNet/Domains/PublicSuffixList+Bundled.swift`, and the counts in `BundledSuffixListTests`. Those tests read the file from the checkout, so they fail until the code and the file agree; the bundled-list tests (§3) then run every rule of the new file against the publisher's algorithm.
5. In the pull request, give the old and the new SHA-256.
6. The reviewer fetches the file again from the same source and compares its SHA-256 with the one in the pull request. The publisher updates the list often, so the reviewer may get a newer one: then the version and commit lines in the two files say which is which, and the author fetches again.

## 2. Host names

`HostName` in `SightCore`: the one rule the product reads host names by, and the one type that holds them. The public suffix list, the policy (`policy-engine.md` §3.1), the registry's model hosts (`actors-and-agents.md` §3) and the name parsers (`name-sources.md` §2.3) all use it, and there is no other copy. It is in `SightCore`, beside `ObservedString`, because the registry may import nothing else. A verdict can rest on a name from one of these meeting a name from another, and two rules that accepted different names would let one never match, or match what it should not.

The rule has two forms. They differ only where a person or a file writes the name:

| | Observed | Written |
|---|---|---|
| For | Text a program or the network gave | Text a data file, stored policy or a person wrote |
| Made by | `HostName(_:)` from an `ObservedString`; `HostName(observedBytes:)` from bytes a parser read; `HostName.isObservedName(_:)` asks without making one | `HostName(written:)`; `HostName(typed:)` for a person, which folds ASCII capitals and drops one final dot first |
| Bytes in a label | ASCII letters, digits, `-` and `_`; capitals are folded | Lower-case letters, digits and `-`, not first or last in a label |
| Labels | One or more | Two or more, so no rule can name a top-level domain such as `com` |
| A final dot | One is dropped | Refused |
| When refused | No name, and no reason given | The first rule broken, as a `HostNameRefusal`, in a fixed order: empty, not ASCII, too long, a final dot, then each label from the left (empty, too long, a byte, a hyphen at an edge), one label, the last label |

Every written name is an observed name in the same bytes, so a name in a rule can always meet a name a program gives. In either form, text is not a host name, and is never looked up, folded or repaired, if:

- it was cut (`ObservedString.isTruncated`, for observed text), even where the part kept ends in a known name;
- it has a byte of 0x80 or above. Nothing is folded: not Cyrillic letters, the dotless i, the Kelvin sign, or the full-width dots U+3002, U+FF0E and U+FF61, which IDNA would treat as dots;
- it is over 253 bytes once one final dot is dropped. That bounds it to 127 labels, so a 4 KiB host of one-byte labels is refused before any lookup;
- it has an empty label or one over 63 bytes;
- it has a byte other than ASCII letters, digits, `-` and `_` between its dots: a space, NUL, `:`, `/`, `@`, `%`, `\`, `*` or `[`, among others;
- it reads as an address: its last label starts with a digit. That covers `203.0.113.7`, `0x7f000001`, `1.2.3.0x4`, `1e1` and `host.1a`; a URL parser reads a last label that is a number, or `0x` and hex digits, as the end of an IPv4 address, and no top-level domain starts with a digit. A digit at the start of another label is fine: `1password.example` is a host name.

Otherwise, in the observed form, its ASCII capitals are made lower case and one final dot is dropped; nothing else changes. Internationalized names arrive as `xn--` labels and are compared as plain ASCII, so a look-alike is simply another name; no form decodes or checks Punycode. Two names are equal when their bytes are, and `isWithin(_:)` says whether a name is a domain or under it, at a label boundary, comparing from the end.

A `HostName` is still untrusted text. It is reached only through `untrusted` and `untrustedBytes`, and printing or dumping it gives a placeholder, `<host name>`.

**How it became one.** Before M2-09 the rule had five copies: `HostName` here, the policy's `ObservedName` and `DomainName`, the name parsers' `NameSourceText`, and the registry's model-host rule, with a sixth in the parsers' random test. A differential test (`OneHostNameDifferentialTests` in `SightPolicy`'s tests) holds the single rule to frozen copies of the old ones, refusals included, on structured inputs (every string over `aA1-_.` up to five symbols, every byte in every position of short names, names around every length limit) and seeded random text, through the parsers' and the registry's own entry points. It allows exactly the changes listed in `name-sources.md` §2.3, at the parsers, the placeholder an observed name prints in the policy, which was `<observed name>`, and the policy's refusal of a name of more than 16 labels, which came later (policy-engine §3.1); it asserts each. Breaking each check of the rule once (the 253- and 63-byte limits, the underscore, a hyphen at an edge, one label, the last label's digit, the final dot, the order of refusals, the written form's capitals) made at least one test fail.

## 3. Registrable domains

`PublicSuffixList.registrableDomain(of:in:)` gives a host's registrable domain: `.domain(name)`, its public suffix and one label more, which may be the host itself; `.none`, when the host is itself a public suffix or has one label; or `.notKnown`, when the list was refused or not read. It never throws.

- **The algorithm is the publisher's** (the Format page, "Formal algorithm"): the rules that match the host; an exception prevails, with its leftmost label removed; otherwise the matching rule with the most labels; with no match, the default rule `*`, one label. Rules are compared byte for byte, in their encoded form. One departure: the publisher's steps take the host as given, a final dot included, where a `HostName` has already dropped one final dot (§2), so `example.co.uk.` and `example.co.uk` have one registrable domain here.
- **One pass.** The index is one table from a rule's encoded name to what it is (a plain rule, the base of a wildcard, or an exception, in which section). A lookup tries each suffix of the host once, shortest first, and allocates only its answer. Because the reader refuses an exception under another, at most one exception can match a host.
- **The two sections are kept apart.** A lookup names the sections it uses: `.icann` alone, or `.icannAndPrivate`. Under the ICANN section `example.github.io` has the registrable domain `github.io`; under both, `example.github.io`. Unrecognized hosts are grouped under both sections. A name a company's customers share (a private-section suffix) is what the knowledge base's shared domains are for (§6.1).
- **Proved against the publisher's algorithm written out literally.** A reference in the test target reads the list's text apart from the product's reader and applies the seven steps to every rule. The fast lookup agrees with it, in both sections, on every rule of the bundled list with none, one and two labels put in front (31,725 hosts), on 4,000 random hosts made from the list's labels, and on 300 random lists with nested wildcards and exceptions in both sections. A registrable domain always ends the host at a label boundary and is one label longer than the public suffix.

## 4. Addresses: This Mac only

`InternetAddress.addressClass` says what an address alone says about where a connection goes: `.thisMacOnly`, `.unspecified` or `.other`. It comes from the address, never from a name: `localhost`, `localhost.localdomain` and anything under `.localhost` are ordinary unrecognized names, since a program can call anything `localhost`.

| Class | Addresses | What a caller does with it |
|---|---|---|
| `.thisMacOnly` | Loopback: `127.0.0.0/8`, `::1`, and `127.0.0.0/8` as an IPv4-mapped address (`::ffff:127.0.0.0/104`) | This Mac only, in either direction |
| `.unspecified` | `0.0.0.0`, `::`, and `0.0.0.0` as an IPv4-mapped address (`::ffff:0.0.0.0`) | As the far end of an outbound connection, this Mac only: a program that connects to it reaches this Mac. As the source of an inbound one, the network: a DHCP client sends from `0.0.0.0`, and so can any host on the local link |
| `.other` | Every other address | With no name, a bare, unrecognized address |

- **One definition of this Mac.** The classes are made of four blocks, `AddressClass.blocks`, in this order: `127.0.0.0/8` and `0.0.0.0/32`, then `::1/128` and `::/128`. The policy's two ranges (`policy-engine.md` §3, `AddressRange.thisMacAsDestination` and `AddressRange.thisMacAsSource`) are made from the same blocks, in the same order, so the knowledge base and the policy cannot disagree on what this Mac is.
- An address alone cannot know its direction, so `.unspecified` is a class of its own and the caller, which knows the direction, decides with `AddressClass.isThisMac(asFarEndOf:)`: the two classes outbound, loopback alone inbound. That is the policy's split, and its ranges are chosen the same way.
- That a connection to `0.0.0.0` or `::` reaches this Mac is how BSD systems have behaved; **Verify** on macOS 26.
- **One reading of an IPv4-mapped address.** `InternetAddress.ipv4MappedAsIPv4` reads `::ffff:0:0/96` as the IPv4 address it carries, and nothing else: the old IPv4-compatible form (`::127.0.0.1`) and translated addresses (`64:ff9b::/96`) are other addresses. The classes and the policy's matching (`policy-engine.md` §3.1) both read an address through it.
- When the definition became one (M2-09), the differential test of §2 held the classes, the two ranges and `isThisMac` to frozen copies of the old definitions on about 120,000 addresses; the probe behind the change had found them equal on 138.8 million, all of `0.0.0.0/8` and `127.0.0.0/8` among them. Moving or dropping any block, letting the unspecified addresses count inbound, or reading another IPv6 form as IPv4 made tests fail.

**Addresses of a local network** (M6-20). `InternetAddress.localNetwork` is a second question, for screens only: is this address of a local network, by the address alone?

| Answer | Addresses | What a sentence may say |
|---|---|---|
| `.linkLocal` | `169.254.0.0/16` (RFC 3927) and `fe80::/10` (RFC 4291) | "an address on a local network": a router must not pass such an address on, so its holder should be on a network this Mac is attached to, or be this Mac itself |
| `.privateUse` | `10.0.0.0/8`, `172.16.0.0/12` and `192.168.0.0/16` (RFC 1918), and `fc00::/7` (RFC 4193) | "an address on a private network", and never whose: homes, companies and VPNs use the same addresses, so do virtual machines and containers on this Mac, and so does this Mac itself |
| none | Every other address | Loopback given as an address with no name: "a program on this Mac". Any other: as before |

- The classes above are unchanged: such an address stays `.other` to them, so nothing the policy decides or the store keeps depends on this answer.
- **A carrier's shared range is neither** (`100.64.0.0/10`, RFC 6598). It lies between a carrier and its customers, and some VPNs use it too, so nothing says whose network it is. Multicast addresses and `255.255.255.255` are neither, since they name no one device. A subnet's own broadcast address, such as `192.168.1.255`, does read as private: the address alone does not say how long the subnet's prefix is, so nothing tells it from any other.
- An IPv4-mapped address is read as the IPv4 address it carries, as above. A translated one (`64:ff9b::/96`) is not.
- The answer is about the address and never says that a device is safe, known or near.
- **What the address alone cannot tell.** The Mac holds link-local addresses itself, one on its loopback interface among them (`fe80::1`), and so can a virtual machine on it. Which interface an address was seen on is not kept, so nothing tells these from a printer's. That is why the words say "an address" and never "a device" or "your network".
- A sentence at 1× and 16× says this (`Destination.sentencePhrase`), and so does a row of a session's page, beside the address (`SessionPlaceRow`, [views.md](views.md) §14.9). The Destination column of a row in Activity, the Network page's list, the inspector's Host field and a hold's prompt keep their own words for an address with no name.

## 5. Cost

Measured again on 10 December 2026, with the one host-name rule (§2), on one Mac (Apple silicon, macOS 27.2.1, release build, other work running), with `PublicSuffixCostTests`, each test alone in its process, in two passes. The range covers both. Targets are the M2-09 plan's. The loads, lookups and heap were measured again on 11 December 2026, once names with a suffix beneath them were marked at load (§1.4), in passes taken while other builds ran on the same Mac; those rows give the later figures.

| Measure | Measured | Target |
|---|---|---|
| Loading the bundled list (10,575 rules), digest compared, every rule read, encoded and indexed, and the names above its rules marked | 5.0 to 5.8 ms median of 30, 7.3 ms at most; the first load 5.2 to 5.9 ms. Three passes alternating with the same code without the marks gave 5.2 to 5.6 ms against 4.8 to 5.1 ms: the marks cost about half a millisecond | 30 ms |
| Loading the costliest list inside the limits for the check of exceptions: one wildcard over 125 one-byte labels and 4,110 exceptions under it, 1 MiB, every rule read, encoded, checked against the others and indexed, no digest | 73.5 to 79.1 ms median of 10, 85.0 ms at most (68.5 to 69.0 ms on 10 December, before the marks; 158.7 ms before the check of nested exceptions looked up slices of each rule instead of copies) | none; the test holds it under 100 ms |
| Loading the list inside the limits with the most names to mark: 4,127 rules of 126 labels, each over a last label of its own, so that each has 125 names above it that no other rule shares, 1 MiB, no digest | 212 to 224 ms median of 10, 233 ms at most; 34.2 MB kept and 52.2 MB at the peak, for about 516,000 marked names. Only the bundled list, pinned by its digest, is ever read in the app, and it marks 1,347 | none; the test holds it under 400 ms and 80 MB at the peak |
| Memory kept by the loaded list | 0.68 MB | 2 MB |
| Peak memory while loading, above the heap before | 1.6 MB, sampled from a second thread about 150 times during the load | 32 MB |
| A lookup, over every rule of the list under one or two labels (10,580 hosts, both sections) | median 88 to 104 ns, 99th percentile 290 to 363 ns (82 to 90 and 248 to 287 ns on 10 December, on a quieter Mac) | 2 µs median, with the knowledge base's lookup (§5.1) |
| The costliest host there is, 127 one-byte labels, with the bundled list | 9.9 to 10.9 µs | none |
| Heap blocks in use over a million lookups | did not grow (3,216 before, 2,215 after) | does not grow |
| Making a `HostName` from observed text | 41 to 57 ns for a 15 to 18 byte name; 282 to 289 ns for 253 bytes | none |
| A 4 KiB host of one-byte labels | refused before any lookup (§2) | refused before any lookup |

Each host's time is the average of 50 lookups in a row, the fastest of three such runs. A lookup allocates only its answer. To reproduce: `SIGHT_MEASURE=suffixes`, release build with `-enable-testing`, filter `PublicSuffixCostTests/.loading the bundled` (then `.loading the costliest`, `.loading the list with the most`, `.a lookup`, `.the heap` and `.normalizing`).

Hostile input, in the debug build the tests run in (`SuffixHostileInputTests`): 60 seeded mutations of the bundled file (cut, bytes changed, a byte order mark, a carriage return, NUL, a high byte, U+FEFF, a long line, a repeated rule, a marker removed, runs of dots) were each read or refused without a trap, the slowest in 0.23 to 0.31 s. Files built to be costly are refused fast: 64 MiB in microseconds, a 1 MiB line after its first 1,025 bytes, a million line feeds in 0.03 to 0.06 s.

### 5.1 The knowledge base

Measured on 11 December 2026 on the same Mac (Apple M5 Pro, macOS 27.2.1, release build, other work running), with `DestinationCostTests`, each test alone in its process, in two passes; the range covers both. The file is the plan's large one: 2,048 services of 8 domains each, the most domains a file may list, with descriptions long enough to bring it to 1,046,689 bytes. Lookups use the bundled public suffix list. Targets are the M2-09 plan's.

| Measure | Measured | Target |
|---|---|---|
| Loading the file: the strict reader, every rule, each domain checked against the bundled list, and the index | 18.2 to 18.5 ms median of 10, 18.9 ms at most; the first load 17.9 to 20.4 ms. Measured again once a domain was also checked for a suffix beneath it (§6.1): 17.0 to 18.8 ms in five passes, 19.8 ms at most, the first load 17.1 to 18.7 ms; three of them alternated with the same code without that check, which gave 17.3 to 17.7 ms against 17.4 to 18.8 ms. Passes taken while other builds ran on the Mac gave 21 to 26 ms and are left out | 30 ms: met for this file |
| Loading a file of the same size whose names, owners and descriptions are combining marks after one letter (2,048 services, 16,384 domains, 1,044,641 bytes) | 33.0 to 33.8 ms median of 10, 34.5 ms at most, 5.7 MB at the peak. The review of 11 December measured 37 to 52 ms for files of non-ASCII text, combining marks the slowest | 30 ms: missed |
| Loading 459 services of 32 domains of 16 labels each, the most labels a domain may have and as many domains as the file's cost to the table's pool allows (§6.1; 14,688 domains, 575,798 bytes) | 63 to 112 ms median of 10 in five passes on 23 December 2026, 3.9 MB at the peak, on a Mac with so much other work running that the file of combining marks above took 149 to 257 ms in the same passes. **Verify** on a quiet Mac | 30 ms: missed as measured |
| Memory kept by the index | 1.27 MB | 2 MB |
| Memory kept by the whole knowledge base (services, their texts and domains, and the index) | 3.18 MB | none |
| Peak memory while loading, above the heap before | 5.7 MB, sampled from a second thread about 600 times during the load | 32 MB |
| A lookup of a recognized host, one to four labels under one of the file's domains (4,000 hosts) | median 81 to 87 ns, 99th percentile 131 to 132 ns | 1 µs median, 5 µs at the 99th percentile |
| A lookup of a host no service names, the knowledge base and the suffix list together (4,000 hosts under real and reserved endings) | median 119 to 129 ns, 99th percentile 262 to 268 ns | 2 µs median |
| Working out 100,000 stored hosts again, half of them recognized | 17.1 to 19.3 ms median of 5 | 0.5 s |
| The costliest host there is, 127 one-byte labels, and a host of 121 labels under a domain | 18.1 to 19.4 µs | none; the test holds it under 50 µs |
| Heap blocks in use over a million lookups | did not grow (25,736 before, 24,735 after) | does not grow |
| A 4 KiB host of one-byte labels | not a host name, so never looked up (§2) | refused before any lookup |

Most of a load used to be spent looking up the Unicode properties of each character of the names and descriptions: about 42 ms. The rule for text shown to people now answers an ASCII character from its code alone (`DataFileText`), with a test that holds both answers equal for all 128, and the load fell to about 17 ms; no answer changed.

**The 30 ms target is met for the plan's large file and missed by two shapes inside the limits.** Text past ASCII still has the Unicode properties of each character looked up, so a file of such texts loads in 33 to 52 ms. A domain is checked against every shorter name it is under for another domain of its own service, so 14,688 domains of 16 labels make about 220,000 such checks. Before a domain had a limit of its own on its labels, 4,000 domains of 127 made about half a million, and took 80 to 105 ms; the reader refuses such a file now, for its labels and for its cost to the table's pool. Memory stays as for the large file.

The lookups' code did not change when the check of §6.1 for a suffix beneath a domain was added, so their figures above stand; passes measured again while other builds ran on the Mac were slower throughout and are not recorded. To reproduce: `SIGHT_MEASURE=destinations`, release build with `-enable-testing`, filter `DestinationCostTests/.loading the largest` (then `.loading files`, `.a lookup`, `.working out`, `.the heap` and `.the costliest`).

## 6. The knowledge base

`DestinationKnowledgeBase` in `SightNet`, from `Packages/SightNet/Sources/SightNet/Destinations/`, reads `destinations.json` and says where a host or an address goes: a service and its category, This Mac only, or not recognized. As in §1.4, the rules are written out here so that the file and the code can be reviewed against the same text. It reads nothing from disk, checks no digest or signature and logs nothing: the caller hands it bytes it has already vouched for (architecture §11.1), and the public suffix list (§1) to check the domains against.

### 6.1 Schema 1

The file is one JSON object. Every field is required, and no other field is allowed, in the file or in a service.

| Field | Rule |
|---|---|
| `schema` | `1`: a whole number of at least 1. A higher one means the file needs a newer Sight |
| `kind` | `destinations`, byte for byte. An agent registry (`agents`) is refused here as another kind of file (`wrongFileKind`), since this reader checks the kind before the other fields. The registry's reader refuses this file too, but for its `services` field (`unknownField`), since it checks its fields before its kind |
| `sequence` | A whole number of at least 1, at most 18 digits, raised with every signed release: the only field that orders files |
| `updated` | The day, `YYYY-MM-DD`, for display only |
| `services` | 0 to 2,048 services |

Each service:

| Field | Rule |
|---|---|
| `key` | 1 to 64 bytes of `a` to `z`, `0` to `9` and `-`, the rule for an agent key; unique in the file. Scopes and stored records keep it, so a released key is never given to another service (M2-19 compares a file with the last release) |
| `name` | Text shown to people, by the rule the registry's names follow (`DataFileText.isDisplayText`: no space at either end, no mark first, nothing that may be drawn as nothing or as something else, nothing newer than Unicode 15.0), 1 to 64 bytes. No two services' names may be equal under canonical equivalence, once each has passed that rule: an accent written as one character or as a letter and a combining mark makes one name. That is all that is compared. Look-alikes are not caught: `Example` and `Ехample` (a Cyrillic letter), `file` and `ﬁle` (a ligature), `Example` and `Ｅxample` (a full-width letter), and a name with U+2800, the blank Braille pattern, at its end, are each read as two names. A reviewer reads every name |
| `owner` | Who runs the service, by the same rule, 1 to 64 bytes. Required: an operator with no public source stays out |
| `category` | One of the fixed list (§6.3), byte for byte |
| `description` | One line on what the service is, by the same rule, 1 to 160 bytes. It describes the service, never what an actor does with it: "Claude Code sends…" is the sentence templates' (M2-10) |
| `domains` | 1 to 32 domains. Each covers itself and every name under it |
| `sharedDomains` | 0 to 8 names under which many customers' content is served, such as one company's ending for its customers' pages (§6.4) |
| `sources` | 1 to 4 addresses of the operator's own pages that state the domains. What is checked: `https://`, then at least one byte, the first not `/`, `?` or `#`; printable ASCII with no space; at most 256 bytes. That is all: nothing checks that a host name follows `https://`, or anything else about the address. For reviewers only: the reader checks them and then drops them, so the app has no way to open, show or log one |

A file lists at most 16,384 domains, shared ones included. The strict reader is given these limits: the file 1 MiB, checked before anything else is read; nesting 8 deep (a schema 1 file nests 4 deep); strings 256 bytes once their escapes are read; numbers 32 characters; 32 members in an object.

A file's strings may also cost the decision table's string pool at most **480 KiB (491,520 bytes)**, the reader's limit on cost (`DestinationLimits.tablePoolBytes`, refused as `tooCostlyForTable`). The pool holds 1 MiB for the whole table (policy-engine §8.1), and a pause must always reach the filter, so each input that puts strings into the pool has a share of it, and this is the knowledge base's (policy-engine §8.5). The cost is counted as the pool counts it: each service's key, each category once however many services are in it, and each domain and shared domain, as its bytes and two more (the string's kind and length). It is counted as the file is read, a key and a category after the category is read and each domain after its own rules pass and before it is kept, so the refusal comes where the counts do and before the strings it bounds are held (`DestinationKnowledgeBase.tablePoolBytes` works the same sum out again from the services, for a test). The other limits of this section bound what reading costs; this one bounds what the file costs the table, and which of the two binds first depends on the shape. At 480 KiB the cost binds before the file's 1 MiB in every shape that is worst for the pool: 71 services of 40 domains of about 170 bytes reach it at 508 KB, 512 services of 32 domains of 27 bytes at 607 KB, and 2,048 services with keys of 64 bytes and 8 domains of 19 bytes at 961 KB. The plan's full file, 2,048 services of 8 domains of 22 to 25 bytes, costs 461,156 bytes and is read. The registry's reader bounds the registry's share in the same way (32 KiB, actors-and-agents §3), and the person's policy has two shares of its own, one of them for its pauses, checked where the app saves it (policy-engine §8.3, §8.5). No file is bundled yet; when one is, a test on the shipped file states its cost and its margin.

**A domain**, in either list, is refused unless it is:

- a host name in the written form of the one rule (§2): lower-case letters, digits and inner hyphens; at least two labels of 1 to 63 bytes; at most 253 bytes; no wildcard, port or final dot; and a last label that does not start with a digit, which keeps out `192.0.2.7`, `api.0x7f` and every other way of writing an address;
- of at most 16 labels (`HostName.maximumListedLabels`, `domainHasTooManyLabels`). The filter reads the domains above a host up to that length and no further (policy-engine §3.1, §8.6), so a longer one would never be matched there. As for every other rule, the whole file is refused and no entry is left out;
- free of any label whose third and fourth bytes are `--`: `xn--` and the other forms reserved for encodings. Schema 1 holds no internationalized name, so no internationalized look-alike can be listed;
- not a name reserved for special use, nor under one: a last label of `localhost`, `local`, `internal`, `invalid`, `onion`, `arpa` or `alt` (RFC 9476, names outside the DNS);
- in the file once, in one list of one service;
- not under another domain of its own service, unless it is one of its own beneath one of its shared domains. An own domain under an own one, a shared domain under a shared one, and a shared domain under an own one are refused. The one nesting allowed is a service's own domain beneath its own shared domain, such as `www.fastly.net` beneath `fastly.net` (M2-23). Which list each domain is in decides it, never whether its matches are shared, which a list that is not known makes true of every domain (§6.5): one file reads, or is refused, whatever the state of the suffix list;
- in `domains`, not a public suffix under either section of the list (§3: its registrable domain under `.icannAndPrivate` is not `.none`). So `github.io` may only be shared, and `co.uk` not even that;
- in `domains`, without a public suffix beneath it under either section (§1.4): no rule of the list under it, and no wildcard rule on it or under it. Beneath such a suffix every customer has a registrable domain of their own, and the name would make every one of them the service's own. So `fastly.net` (above the private suffix `global.ssl.fastly.net`), `amazonaws.com` (above `s3.amazonaws.com`) and `kawasaki.jp` (the base of the ICANN wildcard `*.kawasaki.jp`) may only be shared. On the bundled list this refuses 757 names as a service's own. With it, a domain the reader accepts as a service's own is within the registrable domain of every host under it, which a test holds as a property over the bundled list, the fixture lists and 300 random lists (`DestinationSuffixBeneathTests`);
- in `sharedDomains`, not a public suffix of the ICANN section (`.icann`). A private-section ending such as `github.io`, a name with a suffix beneath it such as `fastly.net`, or a registrable name, may be shared.

A provider whose own hosts sit directly under such a name lists the name as shared, so that a customer's host under it is shown as served by the provider, with the host; and it may list its own hosts beneath the name as its own domains, each with nothing beneath it, so that they are named as its own: `www.fastly.net` beneath a shared `fastly.net`. A provider that lists only its deeper own domains, and not the name, leaves the customers' hosts not named at all.

Domains of different services may nest, such as `cloud.example` for one service and `models.cloud.example` for another: the longer one wins (§6.4). The reader allows `example` and `test`, because fixtures need them; the test that comes with the first bundled file (§6.5) will refuse them.

Schema 1 is frozen at the first signed release (M6). Until then a new category is a change to the docs and the code, not a new schema number.

### 6.2 Reading a file

In this order, stopping at the first refusal:

1. The size, before anything else.
2. The strict reader for data files (`DataFileReader` in `SightCore`, architecture §11.1), with the limits above.
3. The schema, before any other field, so that a newer file is told apart.
4. The text `VERIFY` anywhere, in a key or a value.
5. The kind, before the other fields, so that an agent registry is refused as another kind of file and not for its fields.
6. The file's fields, its sequence and day, and the number of services.
7. Each service, in order: its fields, key, name, owner and description, category, what its key and category add to the cost to the decision table's pool (§6.1), the numbers of domains and shared domains and the file's running count, each domain's rules and its checks against the suffix list (a suffix; for a service's own domain, then a suffix beneath it), what each domain adds to that cost, counted before the domain is kept, its sources; then whether its key or its name came before.
8. The index (§6.4): a domain listed twice in the file, then a domain under another of its own service, unless it is one of its own under one of its shared domains.

The whole file is read, or none of it. Each refusal is one case of `DestinationRefusal`, a fixed list that carries nothing from the file, so that tests and a contributor can tell which rule refused it. A person is told one of three things, the same three as for the agent registry (`kind`): the file is too large, it needs a newer Sight, or it could not be checked. The words belong to the copy guide, never come from the file, and never say that the file was tampered with or that every service is recognized. `DestinationKnowledgeBase.listingNothing(suffixes:)` stands for a file that could not be used: every host is then not recognized.

### 6.3 Categories

`DestinationCategory`, in the copy guide's order (§5 there): `model-providers`, `code-hosting`, `package-registries`, `documentation`, `messaging`, `analytics`, `content-delivery`. Each key is the copy guide's words in lower case with hyphens for spaces, and three are the keys the policy's Coding agent preset already names (`CategoryKey`: `code-hosting`, `package-registries`, `documentation`), so a scope on a category and the knowledge base use one key for it. The words shown to people are the copy guide's and are never in the code. Three things a person sees beside them are not categories, because no file may state them: Your own services (the person's own label, M2-22), Unrecognized (no service matches) and This Mac only (from the address alone, §4). A test reads the copy guide's line of categories and checks that the seven, with Your own services and Unrecognized, are its list in its order.

There is no "Other services" category and no class for services "often used to move data out": both are the owner's questions (`../decisions.md` 56 e), and until he answers neither exists.

### 6.4 Looking a host up

- **A host name** (`lookUp(_: HostName)`): the longest domain, among every service's domains and shared domains, that the host equals or ends with after a dot, compared byte for byte. The answer is `.service`, with the service, the domain that matched and whether it is shared. No domain is listed twice, so the answer never depends on the order of the services in the file; a service's own domain beneath its own shared domain is the longer, and wins. No service's own domain has a public suffix beneath it (§6.1), so a host matched through one is that domain's owner's: its registrable domain is the domain or above it, never a customer's under a suffix. The lookup checks nothing of this again; the reader's one rule is what holds it.
- **No match** is an answer of its own, never an error: `.notRecognized` with the host's registrable domain under both sections (§3), for grouping and for "Owner not known"; `.none` for a host that is a public suffix or has one label, and `.notKnown`, never `.none`, when the list was refused or not read.
- **Observed text** (`lookUp(_: ObservedString)`) is read by the observed form of the rule (§2) and compared only as a `HostName`. Text that is not a host name gives `.notAHostName` and is never looked up: cut text even when the part kept ends in a known name; a byte of 0x80 or above (a Cyrillic letter, the dotless i, the Kelvin sign, a full-width dot); an empty label; a space, NUL, `:`, `/`, `@`, `%`, `\` or `*`; a last label that starts with a digit. Capitals are folded and one final dot is dropped; an `xn--` label is compared as plain ASCII, so a look-alike is simply another name.
- **An address** (`lookUp(farEnd:name:direction:)`): if the far end is this Mac for a flow in that direction (§4), the answer is `.thisMacOnly`, whatever name came with it: the address wins, and the caller keeps the name to show at 16×. Otherwise the name is looked up, and with no name the answer is `.bareAddress`.
- **A shared match** (`DestinationMatch.isShared`) says who serves the host, not whose content it is. Screens show the host at every depth, and a scope never reaches a shared domain.
- **A scope** on a category or on one service stands for the services' own domains with every name under them, never a shared domain. Where domains nest, the longest match decides whose a name is, as in the lookup. An entry that lets flows through does not cover what belongs to a service the entry does not cover, or what is on a shared domain, beneath one of its own domains; one that holds or notes is only a floor there, and a Never still stops it (policy-engine §8.2). A category covers every service in it, so what one of them owns beneath another's domain stays inside. `scopeDomains(in:)` and `scopeDomains(of:)` give those domains, in the file's order, and give none unless `suffixCheck` is `.checked`. A key the file does not list stands for nothing. The policy compiler does not ask these two, so what they give says nothing of what an entry does. It takes every service's own and shared domains as the file lists them, and its table says whether the list was known. When it was not, a Never still stops every name under the own domains, and an entry that lets flows through matches only the own domains' exact names (§6.5, policy-engine §8.2). `services(in:)` gives a category's services, in the file's order, for screens.
- **How.** One table maps each domain's bytes to the service's place, the domain's place and whether it is shared, eight bytes in all. A lookup tries each suffix of the host that starts at a label and has at least two labels, longest first, and the first the table holds is the answer: at most 126 tries for the longest host there can be, since a host is at most 253 bytes. It allocates nothing but its answer, builds no pattern and compares no text as `String`.

### 6.5 When the public suffix list is not known

A list that was refused or not read cannot say whether a domain is a public suffix, and `.notKnown` never passes as "not a suffix". The rulings keep the knowledge base in use when the list cannot be (`../decisions.md` 56 a), so the reader does not refuse the file for it. Instead, what never widens a match:

- `suffixCheck` is `.notChecked` with the list's refusal, for the app's one diagnostics line;
- every match is shared, through any domain: services are still named, and screens show the host. Neither a suffix nor a suffix beneath a domain can be checked, so this is for screens only, and `scopeDomains` gives none;
- the policy compiler takes the list from the knowledge base (`DestinationKnowledgeBase.suffixes`) and sets the header's "suffix list not known" bit. The domains go into the table as the file lists them, own and shared. A Never or a Stop rule on a category or a service then still stops its own domains and every name under them, while an entry that lets flows through matches only a name that is itself an own domain (policy-engine §8.2). Nothing is matched through a shared domain, with the list known or not;
- a host no service names has a registrable domain that is `.notKnown`;
- a domain for which the list answers `.notKnown` to whether a suffix is beneath it is kept, as for `.absent`, by the reader, one of the query's two callers. Keeping it is safe only because of the two rules above: every match is shared, and nothing that lets flows through reaches a name under the domain. `DestinationSuffixBeneathTests` holds the first with each kind of list not known, and `SuffixListNotKnownTests` in `SightPolicy` the second. The other caller is the decision table's compiler (M3-20), which holds the observed host for a name whose registrable domain has a suffix beneath it, `.present` and `.notKnown` alike (policy-engine §8.2). The two answers come from one list, so while the list is the same the compiler cannot meet `.notKnown` after the registrable domain was known;
- every rule that needs no list still refuses.

No knowledge base file is bundled yet. The first one (M2-09) brings a test that reads it with the bundled list, which will keep a public suffix, and a service's own domain above one, out of a released file.

### 6.6 Tests

- **Refusals.** At least one case for each of the 36 refusals (the cost to the table's pool in `DestinationTablePoolTests`), each seen failing before its rule was written (`DestinationRefusalTests`, `DestinationRefusalCases`, `DestinationDomainRefusalCases`), and every limit at and one past its edge (`DestinationLimitTests`), the four structural ones included. The depth limit is held at the top of the file and inside a service, and each of those rows works out its own depth from its file, so none can be counted wrong by eye.
- **A suffix beneath a domain.** `PublicSuffixBeneathTests` holds the names the list marks (§1.4) to a scan of every rule, written apart from the index, over every name around the bundled list's rules (22,733) and 300 random lists with nested wildcards and exceptions. `DestinationSuffixBeneathTests` refuses `code.example` as a service's own domain on a fixture list with the private suffix `pages.code.example` beneath it, and the review's four smallest inputs on the bundled list (`fastly.net`, `amazonaws.com`, `bedrock-agentcore.us-east-1.amazonaws.com`, `kawasaki.jp`), reads each as shared with the customer's host a shared match, and holds the property of §6.1 for every name around the rules of the bundled list, the fixture lists and 300 random lists.
- **Scopes.** `DestinationScopeTests`: a category or a service stands for its own domains only, in the file's order, each looked up as its own service's through itself; nothing with a list that was refused or not read, or for a key the file does not list.
- **Lookup.** Tables of look-alikes, label boundaries, nested and shared domains, cut and long text, and addresses (`DestinationLookupTests`, `DestinationAddressTests`); a short host decoded from a record as cut is not a host name; copy guide §8's invented hosts through a fixture (`telemetry.toolchain.example` resolves, `files.drop.example` is not recognized, `127.0.0.1:5432` is This Mac only); `github.io` and `co.uk` on the bundled list.
- **Against a reference.** `DestinationPropertyTests` holds the lookup to a plain reference that compares the host with every listed domain, over seeded random files with domains nested across services, shared ones, and a service's own domains beneath its own shared ones, and hosts built from their labels with changes of case, final dots, look-alikes, addresses and text that is no name; the same file with its services shuffled gives the same answers. 400 files of 120 hosts by default. The generator makes all four nestings within one service, putting a label in front of a service's name or taking one off; it lists only an own domain under a shared one, and each other nesting it made is added to its file and must be refused (`DestinationPropertyTests+Nesting`). `DestinationNestingTests` reads the allowed nesting and refuses each other one, in both orders where the lists allow one, with the list known and with each kind of list not known.
- **Hostile input.** `DestinationHostileInputTests`: the valid file cut at every byte, every byte of it changed to each of seven others, and 6,000 seeded files by default with bytes changed, cut, a key repeated, bytes that are not UTF-8, services repeated, counts at and past their limits, deep nesting, and look-alike, Unicode, suffix, one-label and address text, a name with a suffix beneath it and a name under `.alt` where a domain goes. Nothing traps, and whatever reads holds every rule of §6.1, checked again by rules written in the test.
- Both seeded tests name the seed of a failure and take `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT`. A long run on 11 December 2026, release build, from seed 1,000,000: 200,000 hostile files, of which 18,054 read and the rest were refused under 22 different rules, none trapped and none read in breach of a rule, the slowest in 24 ms; and 10,000 random files with 1.2 million hosts, every answer equal to the reference's (524,788 named, 86,338 through a shared domain, 419,329 not recognized, 169,545 not a host name).
- **Mutations.** Each rule of the reader and the lookup, each limit and the ASCII answer of `DataFileText` was broken once, 78 changes in all; each made at least one test fail, or the tests trap, except three. Two change no answer: a reserved label checked only from five bytes (a four-byte label with `--` as its third and fourth bytes ends in a hyphen, which the written form refuses first), and the knowledge base's own size check made one byte looser (the strict reader checks the same limit; the early check only saves copying a larger file). The third, comparing service keys as Swift text, now fails a test of its own: a key read from a file is ASCII, so only a key made directly can show it. An independent review then broke 59 more; its one survivor, the lookup making cut text whole again, now fails the test of a short host decoded as cut.
- **Mutations of the fix round** (11 December 2026). Each new rule was broken once, 21 changes; each made at least one test fail except three that change no answer. Not marking from exceptions survives, since an exception's wildcard, which the list's reader requires at its parent, marks the same names. A lookup of a registrable domain taking notice of the mark, by adding it to the kinds a lookup uses or to the plain rules, survives, since the lookup tests only the bits of rules, wildcards and exceptions in what it uses; the mark sharing a rule's bit fails 13 tests. The others: the reader not checking, a wildcard's base or the names further up not marked, the walk stopping a step early, only one section marked, a refused list taken to know a suffix, shared domains checked too, a scope with shared domains or with an unchecked list, a service scope for any key, `.alt` allowed, the lookup making cut text whole again, and the depth limit one more or one less.
