# Destinations: naming where a connection goes

How 16x Sight turns a host name into a service and a category ("GitHub, code hosting"). Ticket M2-09. This document describes the parts that exist today and grows as the ticket's pull requests land.

**Status:** `SightNet` reads the bundled public suffix list (§1), turns observed text into host names (§2), works out registrable domains (§3) and says from an address alone whether a connection stays on this Mac (§4). Nothing in the app calls this code yet, and the app does not ship the file yet. The knowledge base of services (`destinations.json`) and its lookup arrive with the next pull request of M2-09.

## 1. The public suffix list

### 1.1 What it is, and what Sight needs it for

The public suffix list is a list of the endings under which people and companies register names: `com`, `co.uk`, and also endings such as `github.io`, under which each customer of a service gets a name of their own. It is maintained in the open and published at <https://publicsuffix.org/>.

Sight needs it for two things:

- **Grouping hosts that no entry names.** For a host such as `cdn7.static.shop.example.co.uk`, the list says that `co.uk` is a public suffix, so the registrable domain is `example.co.uk`. Sight can then show the hosts of one owner together and say "Owner not known" once, instead of once per host.
- **Refusing an entry that claims too much.** The knowledge base may not list a public suffix as one service's domain. If it listed `github.io` as GitHub's, every customer's page there would be named as GitHub.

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
- **Unicode labels are encoded once, at load,** by our own RFC 3492 encoder (`Punycode`), written from the RFC's prose with every overflow checked and its output bounded. There is no decoder. Each encoded label gets the `xn--` prefix, the form observed host names arrive in.
- **No Unicode tables at run time.** Whether the list's Unicode labels are NFC, lower case, and made only of letters, marks, digits and hyphens is checked by a test on the bundled file, not by the app, so the same bytes give the same rules on every macOS. The same test target checks the encoder against the publisher's own notes of the Punycode form above 167 of the list's internationalized rules.
- **A refused list does not stop the app.** Services are still named from the knowledge base; only registrable domains are then `.notKnown`, and are shown as unknown, never as none. `PublicSuffixList.notRead` stands for a file that could not be read at all, with the same effect.

### 1.5 Updating the file

Done by a pull request, before a release:

1. Fetch the file from the one source above. Do not take it from a mirror, a package or another project.
2. Replace `Resources/Registry/public_suffix_list.dat` with it. Do not edit it.
3. Update the table in §1.2 and the entry in `NOTICE`: version, commit, SHA-256, size and counts.
4. Update `bundledSHA256`, `bundledVersion` and `bundledCommit` in `Packages/SightNet/Sources/SightNet/Domains/PublicSuffixList+Bundled.swift`, and the counts in `BundledSuffixListTests`. Those tests read the file from the checkout, so they fail until the code and the file agree; the bundled-list tests (§3) then run every rule of the new file against the publisher's algorithm.
5. In the pull request, give the old and the new SHA-256.
6. The reviewer fetches the file again from the same source and compares its SHA-256 with the one in the pull request. The publisher updates the list often, so the reviewer may get a newer one: then the version and commit lines in the two files say which is which, and the author fetches again.

## 2. Host names

`HostName` in `SightNet`: a host name a provider observed, once it has passed the rules that let it be looked up. It is made only from an `ObservedString`; there is no way to make one from a `String`.

Observed text is not a host name, and is never looked up, folded or repaired, if:

- it was cut (`ObservedString.isTruncated`), even where the part kept ends in a known name;
- it has a byte of 0x80 or above. Nothing is folded: not Cyrillic letters, the dotless i, the Kelvin sign, or the full-width dots U+3002, U+FF0E and U+FF61, which IDNA would treat as dots;
- it is over 253 bytes once one final dot is dropped. That bounds it to 127 labels, so a 4 KiB host of one-byte labels is refused before any lookup;
- it has an empty label or one over 63 bytes;
- it has a byte other than ASCII letters, digits, `-` and `_` between its dots: a space, NUL, `:`, `/`, `@`, `%`, `\`, `*` or `[`, among others;
- it reads as an address: its last label starts with a digit. That covers `203.0.113.7`, `0x7f000001`, `1.2.3.0x4`, `1e1` and `host.1a`; a URL parser reads a last label that is a number, or `0x` and hex digits, as the end of an IPv4 address, and no top-level domain starts with a digit. A digit at the start of another label is fine: `1password.example` is a host name.

Otherwise its ASCII capitals are made lower case and one final dot is dropped; nothing else changes. Internationalized names arrive as `xn--` labels and are compared as plain ASCII, so a look-alike is simply another name.

This is the same rule as the policy's (`policy-engine.md` §3.1: `ObservedName` for observed names, whose address rule `DomainName` shares). The tests hold a copy of `ObservedName`'s whole table, and both give the same answer on every row. The product keeps one rule for observed host names.

A `HostName` is still untrusted text. It is reached only through `untrusted`, and printing or dumping it gives a placeholder.

## 3. Registrable domains

`PublicSuffixList.registrableDomain(of:in:)` gives a host's registrable domain: `.domain(name)`, its public suffix and one label more, which may be the host itself; `.none`, when the host is itself a public suffix or has one label; or `.notKnown`, when the list was refused or not read. It never throws.

- **The algorithm is the publisher's** (the Format page, "Formal algorithm"): the rules that match the host; an exception prevails, with its leftmost label removed; otherwise the matching rule with the most labels; with no match, the default rule `*`, one label. Rules are compared byte for byte, in their encoded form.
- **One pass.** The index is one table from a rule's encoded name to what it is (a plain rule, the base of a wildcard, or an exception, in which section). A lookup tries each suffix of the host once, shortest first, and allocates only its answer. Because the reader refuses an exception under another, at most one exception can match a host.
- **The two sections are kept apart.** A lookup names the sections it uses: `.icann` alone, or `.icannAndPrivate`. Under the ICANN section `example.github.io` has the registrable domain `github.io`; under both, `example.github.io`. Unrecognized hosts are grouped under both sections. A name a company's customers share (a private-section suffix) is what the knowledge base's shared domains are for (M2-09, next pull request).
- **Proved against the publisher's algorithm written out literally.** A reference in the test target reads the list's text apart from the product's reader and applies the seven steps to every rule. The fast lookup agrees with it, in both sections, on every rule of the bundled list with none, one and two labels put in front (31,725 hosts), on 4,000 random hosts made from the list's labels, and on 300 random lists with nested wildcards and exceptions in both sections. A registrable domain always ends the host at a label boundary and is one label longer than the public suffix.

## 4. Addresses: This Mac only

`InternetAddress.addressClass` says what an address alone says about where a connection goes: `.thisMacOnly`, `.unspecified` or `.other`. It comes from the address, never from a name: `localhost`, `localhost.localdomain` and anything under `.localhost` are ordinary unrecognized names, since a program can call anything `localhost`.

| Class | Addresses | What a caller does with it |
|---|---|---|
| `.thisMacOnly` | Loopback: `127.0.0.0/8`, `::1`, and `127.0.0.0/8` as an IPv4-mapped address (`::ffff:127.0.0.0/104`) | This Mac only, in either direction |
| `.unspecified` | `0.0.0.0`, `::`, and `0.0.0.0` as an IPv4-mapped address (`::ffff:0.0.0.0`) | As the far end of an outbound connection, this Mac only: a program that connects to it reaches this Mac. As the source of an inbound one, the network: a DHCP client sends from `0.0.0.0`, and so can any host on the local link |
| `.other` | Every other address | With no name, a bare, unrecognized address |

- An address alone cannot know its direction, so `.unspecified` is a class of its own and the caller, which knows the direction, decides. This is the policy's split (`policy-engine.md` §3, `AddressRange.thisMacAsDestination` and `AddressRange.thisMacAsSource`): the two classes outbound, loopback alone inbound.
- That a connection to `0.0.0.0` or `::` reaches this Mac is how BSD systems have behaved; **Verify** on macOS 26.
- No other IPv6 form is read as IPv4: the old IPv4-compatible form (`::127.0.0.1`) and translated addresses (`64:ff9b::/96`) are other addresses, as in policy matching (`policy-engine.md` §3.1).

## 5. Cost

Measured on 10 December 2026 on one Mac (Apple silicon, macOS 27.2.1, release build, other work running), with `PublicSuffixCostTests`, each test alone in its process, in two passes. The range covers both. Targets are the M2-09 plan's.

| Measure | Measured | Target |
|---|---|---|
| Loading the bundled list (10,575 rules), digest compared, every rule read, encoded and indexed | 5.4 to 6.0 ms median of 30, 6.8 ms at most; the first load 5.5 to 6.0 ms (three passes) | 30 ms |
| Memory kept by the loaded list | 0.68 MB | 2 MB |
| Peak memory while loading, above the heap before | 1.6 MB, sampled from a second thread about 200 times during the load | 32 MB |
| A lookup, over every rule of the list under one or two labels (10,580 hosts, both sections) | median 99 to 102 ns, 99th percentile 298 to 307 ns | 2 µs median, with the knowledge base's lookup (next pull request) |
| The costliest host there is, 127 one-byte labels | 10.3 to 10.7 µs | none |
| Heap blocks in use over a million lookups | did not grow (3,075 before, 2,074 after) | does not grow |
| Making a `HostName` from observed text | 65 to 77 ns for a 15 to 18 byte name; 330 to 341 ns for 253 bytes | none |
| A 4 KiB host of one-byte labels | refused before any lookup (§2) | refused before any lookup |

Each host's time is the average of 50 lookups in a row, the fastest of three such runs. A lookup allocates only its answer. To reproduce: `SIGHT_MEASURE=suffixes`, release build with `-enable-testing`, filter `PublicSuffixCostTests/.loading` (then `.a lookup`, `.the heap` and `.normalizing`).

Hostile input, in the debug build the tests run in (`SuffixHostileInputTests`): 60 seeded mutations of the bundled file (cut, bytes changed, a byte order mark, a carriage return, NUL, a high byte, U+FEFF, a long line, a repeated rule, a marker removed, runs of dots) were each read or refused without a trap, the slowest in 0.23 to 0.31 s. Files built to be costly are refused fast: 64 MiB in microseconds, a 1 MiB line after its first 1,025 bytes, a million line feeds in 0.03 to 0.06 s.
