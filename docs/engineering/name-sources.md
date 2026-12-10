# Name sources: reading DNS answers and TLS ClientHellos

How 16x Sight reads a destination's name from the bytes a program exchanges: the answer to its DNS question, and the server name in the first message of its TLS connection. Ticket M2-08, NET-5 and NET-7. This document covers the first part of the ticket, the two parsers. The second part, a table of recent answers and the choice of a flow's name with its "name hidden" reasons, adds to it.

**Status:** the two parsers are in `Packages/SightNet/Sources/SightNet/NameSources/`, with their tests. Nothing calls them yet: no packet is captured and no flow is read for them until the network filter and part 2 wire them in.

## 1. What they are for

A destination's name comes from, in order (`architecture.md` §5.2): the flow's own remote host name; a recent DNS answer seen for the flow's address; the server name in the TLS ClientHello. The parsers here supply the second and the third.

| Parser | Reads | Gives |
|---|---|---|
| `DNSAnswerParser.parse(_:)` | One DNS message, without TCP's two-byte length | `DNSAnswerReading`: an answer (the asked name, and each address the message gives for it with its time to live), "not used" with a reason, or malformed with a reason |
| `TLSClientHelloParser.parse(_:)` | The first bytes a program sent on a TCP connection, which may not hold all of the hello yet | `TLSClientHelloReading`: not TLS, need at least so many more bytes, a summary, malformed with a reason, or too large |

Every byte they read was written by a program Sight does not control. Both are written as if every input were made to break them.

## 2. Rules both follow

### 2.1 The input type

Both take a `Span<UInt8>`: a view of bytes someone else owns, with every index checked.

- The network filter receives `Data`, and `data.span` is a view of it with no copy. Tests and other callers pass `array.span`, also with no copy. A slice is bound to a local first (`let part = data[range]`, then `part.span`), because a span cannot outlive what it views.
- A span counts from 0 even when it views a slice of `Data`, whose own indices do not. That removes a common mistake in parsers that take `Data`.
- A span cannot escape the call, so a parser cannot keep a reference to the input after it returns.
- The parsers do not import Foundation.

The one copy a parser makes is the ClientHello's handshake message, put together from its records (§4.2). It is bounded by `NameSourceLimits.tlsBytesExamined`, and dropped when the call returns.

### 2.2 Pure, bounded and checked

- Synchronous, with no I/O, logging, clock or mutable global state. The answer depends only on the bytes.
- No force unwrap, `try!`, unsafe pointer, or arithmetic that can trap. Every read is preceded by a check of what is left: most go through `NameSourceWire`, and the DNS name walk and the TLS record header check their own bounds the same way. The span's own index check stays as a second line: if a check were wrong, the read would stop the process rather than read memory outside the input. In the network filter that stop would drop connections, which is why the random tests run with every test run.
- Every limit is a named constant in `NameSourceLimits` with its reason (§2.4). Memory is bounded by the limits alone. Time grows at most in proportion to the input, by a factor the limits bound: a DNS record of 16 bytes can make the parser read a compressed name of 255 bytes and compare it with the 9 names of a full CNAME chain. §7 gives the worst cases measured.
- Every refusal is a fixed enum case that carries nothing from the input. Text leaves a parser only as `ObservedString`.

### 2.3 The name rule

A name leaves either parser only if it follows the observed form of the one host-name rule, `HostName` in `SightCore` (`destinations.md` §2): every byte an ASCII letter, digit, hyphen or underscore, with dots between labels; no label empty or longer than 63 bytes; at most 253 bytes once one final dot is dropped, the lengths DNS allows, so a name that breaks them cannot be looked up; and a last label that does not start with a digit, since a URL parser reads such a label as the end of an IPv4 address and no top-level domain starts with one. ASCII letters are lowercased and one final dot is dropped; nothing else is changed. A name that breaks the rule is counted as unusable, and is never escaped, repaired or cut to fit. Whether a name is internationalized belongs to the layer that matches names: an `xn--` label is plain ASCII here.

In a DNS message each label carries its own length, so a dot inside a label is a byte like any other and makes the name unusable; the labels are then joined by dots and the rule is applied to the whole, with no copy beyond the one the joining makes (`HostName.isObservedName`). A server name in TLS is dotted text: RFC 6066 §3 writes a host name without a trailing dot, and one final dot is dropped as the rule drops it; an empty label anywhere else breaks the rule.

Each name leaves as an `ObservedString` that passed the rule when it was read. A consumer makes a `HostName` from it, which checks it again, so a reading that was decoded, or crossed a process boundary, is checked where it is used.

Until M2-09 the parsers kept a rule of their own, which gave a name whose last label starts with a digit (`192.0.2.1`, `host.1a`) and kept a server name's final dot as sent. No entry of a policy could name such a name, so no verdict changed when it became unusable. The counts did: such a server name now sets `hasUnusableServerName`, such an asked name is "not used", and such an alias target ends the chain and counts in `unusableNames`, with the owner of the record that gives its address.

### 2.4 Limits

| Constant | Value | Why |
|---|---|---|
| `nameWireBytes` | 255 | The longest name on the DNS wire (RFC 1035 §2.3.4, §3.1; RFC 2181 §11) |
| `nameTextBytes` | 253 | The same name as text, without a final dot: `HostName.maximumBytes` |
| `labelBytes` | 63 | The longest label (RFC 1035 §2.3.4): `HostName.maximumLabelBytes` |
| `dnsMessageBytes` | 65,535 | TCP carries a DNS message's length in two bytes (RFC 1035 §4.2.2), and no UDP datagram is larger |
| `dnsRecordsExamined` | 64 | Real answers hold a handful of records. This bounds a message of tens of thousands of tiny records, and, with the limit on links, what comparing each record's names with the names of the chain can cost (§7) |
| `dnsAliasLinks` | 8 | A few links are usual. A longer chain is flagged and not followed, so that the work a message can ask for stays low |
| `dnsAddresses` | 64 | More addresses than this for one name is not an answer a program uses. Each address comes from its own record and 64 records are examined, so no message reaches it |
| `dnsPointerJumps` | 127 | A name has at most 127 labels, and a compressor needs at most one pointer for each |
| `tlsRecordFragmentBytes` | 16,384 | The largest record (RFC 8446 §5.1) |
| `tlsBytesExamined` | 16,389 | One full record, its 5-byte header included (§4.2) |
| `tlsProtocolNamesKept` | 8 | Clients offer two or three ALPN names; the rest are counted |

## 3. DNS answers

### 3.1 What is used

Only a response (QR set) to a standard query (OPCODE 0) with response code 0 and exactly one question of class IN (RFC 1035 §4.1.1, §4.1.2). Anything else is "not used", with a fixed reason: a query, another opcode, an error response, no question or several, another class, or an asked name that breaks the name rule. None of these is an error. The question's type is not checked: whatever was asked, addresses for the asked name in the answer section are addresses for it.

Only the answer section is read. Authority and additional records, and anything after the answer section, are never read.

### 3.2 The answer

- **CNAME links** are followed from the asked name, wherever the records are in the section. One name may have only one target (RFC 2181 §10.1): two different targets for one name make the message malformed, so no two readers can follow different chains. The same record twice is one link. A target already in the chain is a loop and malformed. A target that breaks the name rule ends the chain and is counted. At most 8 links are followed; a 9th is flagged and not followed.
- **Addresses** are taken from A records (four bytes, RFC 1035 §3.4.1) and AAAA records (sixteen bytes, RFC 3596 §2.2) of class IN whose owner is the asked name or a name the chain reaches. Data of any other length is malformed. The same address twice is kept once. At most 64 are kept. Each address comes from its own record and at most 64 records are read, so a message cannot reach this limit: the limit on records is flagged first.
- **Time to live.** A value with its top bit set counts as 0 (RFC 2181 §8). An address reached through links is given the smallest time to live on the way to it, its own and that of each link, since the asked name maps to it only while every link holds; a repeated address keeps its smallest.
- **Everything else** (other types, other classes, other owners) is skipped by its stated length and counted. At most 64 records are read; more is flagged.
- The answer also says how many records were read and skipped, how many names in A, AAAA or CNAME records of class IN broke the name rule, and which limits stopped the reading.

### 3.3 Names and compression

A name is read label by label, following compression pointers (RFC 1035 §4.1.4):

- A pointer stands for a name written earlier, so the labels it leads to must lie **wholly before the run of labels it ends**: the run that started at the name, or where the previous pointer landed. The target is before that run's start, and every byte read from there on is too. Each run is then before the one that pointed to it, no byte is read twice, and no loop can form, whatever the bytes. (Pointing before the pointer itself is not enough: a label followed by a pointer back to that label would loop.)
- A pointer may not point into the 12-byte header, where no name can be.
- One name follows at most 127 pointers.
- The two label types RFC 1035 reserves (top bits `01` and `10`) are malformed. `01` is the extended label type of RFC 6891 §5, of which none is in use.
- A name is at most 255 bytes on the wire, counted as it is read, so a pointer cannot make it longer.
- A CNAME record's name must fill its data exactly (RFC 1035 §4.1.4: a compressed name in a field with a length is counted as written).

### 3.4 Size and truncation

A message of more than 65,535 bytes is malformed. One that ends inside its header or question is cut short. If it ends inside its answer section:

- With the truncation bit set, the records that arrived whole are used, and the answer says it was truncated. RFC 2181 §9 tells the program that asked to discard such a reply and ask again over TCP; Sight is not that program, and the program's next answer is read as well.
- With the bit clear, the message is malformed.

## 4. TLS ClientHellos

### 4.1 Deciding "not TLS" early

A connection is not TLS as soon as one of these fails (RFC 8446 §5.1, §4):

| Byte | Must be |
|---|---|
| 1st | 22, a handshake record |
| 2nd | 3, the major version of every TLS record version |
| 6th, the first of the record's fragment | 1, a client hello |

So a connection that is not TLS is released after one, two or six bytes. The minor version is not checked: RFC 8446 §5.1 says a receiver ignores the record version, and only its major version is used, to tell what is not TLS. That is a departure from the RFC: a first record whose major version is not 3 is "not TLS", and a later one is malformed (§4.2). The result is no name, never a false one.

### 4.2 Records

A ClientHello may be split over several handshake records (RFC 8446 §5.1). The parser puts it back together:

- Every record is a handshake record (22) with a 3.x version, and is neither empty nor longer than 2^14 bytes. A later record whose major version is not 3 is malformed, though RFC 8446 §5.1 says a receiver ignores the record version (§4.1). Another record type before the hello is complete is malformed: handshake messages are not interleaved with other records.
- The hello must end where a record ends, since a ClientHello is aligned with a record boundary (§5.1). Bytes after it in the same record make it malformed. Records after it are never read.
- At most 16,389 bytes are examined, record headers included: one full record. A hello in one record always fits, and so does one split over several records while its headers and fragments together are no larger. A hello made of tiny records to make the reading slow does not: a hello of 2,731 bytes in one-byte records fits, one of 2,732 does not. Past the limit the answer is "too large", given as soon as the hello's stated length and the record being read show it cannot fit. The header of a record still to come is not counted then, so a hello that only that header would take past the limit is refused when the header arrives.

**More bytes never change a definite answer.** Every answer but "need more bytes" is decided from bytes already read, in the same order whatever follows, and is checked against the fewest bytes the hello could still need. The tests check this for every prefix of every hello they build (§6.3).

From a record that has not fully arrived, only what the handshake header still lacks is copied, since the hello cannot end inside it.

**How many more bytes.** An answer that needs more says how many at least, `needMoreBytes(atLeast:)`, so that a caller that reads again from the start waits for them instead of reading after every byte. The count is the fewest further bytes after which the input could hold a whole hello, as far as the record and handshake lengths that have wholly arrived tell. With fewer than that many further bytes the answer cannot be a hello. A refusal (not TLS, malformed, too large) may still come sooner, and a definite answer never changes with more bytes. The count is at least 1.

The message's length counts once its four-byte handshake header has arrived. Before that, the message is taken to be as short as it could be: 45 bytes (the header and the 41 fixed bytes of §4.3), or the bytes of the records whose length has arrived, whichever is more, since it ends where a record ends.

| Where the bytes end | The count |
|---|---|
| In a record's header, 0 to 4 of its 5 bytes arrived | The message bytes still missing, and what the header still lacks; this record is taken to carry the rest of the message. Before anything has arrived that is 50, one record of 5 and 45 bytes; after the first byte, 49 |
| Inside a record whose header has arrived | What the record still lacks of the message, and, if the message is longer than the records so far with this one, 5 for one more record's header and the rest of the message |

So for a hello in one record, once its header has arrived, the count is exactly the bytes still missing. For the hello of 16,050 bytes in one-byte records that a review measured, after 50 bytes it is 2,670: the 2,667 message bytes still missing and the 3 that the ninth record's header lacks.

The count is exactly the fewest further bytes a whole hello needs, and the tests build a hello of exactly that many more bytes after every prefix of every hello they build where no length has partly arrived (§6.6). In three cases it is less, and still a lower bound:

- **A length partly arrived** counts for nothing until all of it has: the first byte of a record's length, or the first one or two of the handshake length. After `22 3 1 64` the count is 46, though a first record of at least 16,384 bytes needs more. Each such place costs a caller that waits for the count one more reading at most, since the length has wholly arrived by the next.
- **A body already broken** gets a count all the same: the body is read only once the message is whole. No hello can come of it.
- **The limit** is left out of the count. In a hello split over several records the count can take the input past the 16,389 bytes examined: by up to 5 bytes once the handshake length has arrived (the next record's header), and by up to 18 before (three one-byte records come before a record of 2^14 bytes, which the count takes to carry the whole message). No hello can then be read, and the parser refuses the input when the next record's header or the handshake length has arrived, before the count is reached. So a caller that waits for the count never holds more than 16,407 bytes.

The count belongs to the reading's `Codable` form, `{"needMoreBytes":{"atLeast":46}}`; the form written before it, `{"needMoreBytes":{}}`, no longer decodes. Nothing stores a reading or sends one to another process.

A caller that waits each time for the count reads a hello again a few dozen times at most, instead of once a byte (§7).

### 4.3 The body

It is walked as RFC 8446 §4.1.2 lays it out, every length checked against its bounds and against what is left:

| Field | Rule |
|---|---|
| `legacy_version`, `random` | 2 and 32 bytes. A body shorter than its fixed fields (41 bytes with one cipher suite and one compression method) is malformed as soon as its length is read |
| `legacy_session_id<0..32>` | At most 32 bytes |
| `cipher_suites<2..2^16-2>` | At least one suite, a whole number of two-byte suites (§3.4) |
| `legacy_compression_methods<1..2^8-1>` | At least one |
| `extensions<8..2^16-1>` | Optional: no bytes after the compression methods is a hello with no extensions, and so with no name. If present, at least 8 bytes, it ends where the hello ends, and it holds whole extensions |

The random, the session id, the cipher suites, the compression methods and every extension but four are skipped by their lengths. Nothing from them is kept, returned or printed.

### 4.4 The four extensions read

A second copy of any of these is malformed (RFC 8446 §4.2 allows one of each type). Repeats of other types are not checked: nothing is taken from them, so nothing could be read two ways.

- **server_name** (type 0, RFC 6066 §3): a list that fills the extension, of exactly one entry, of type `host_name` (0), of 1 byte or more. A second entry is malformed, never "take the first", so two readers cannot take different names. The name then follows the name rule (§2.3), or is counted as unusable.
- **encrypted_client_hello** (type 0xfe0d, RFC 9849 §5): an outer one, whose cipher suite (4 bytes), config_id (1), `enc<0..2^16-1>` and `payload<1..2^16-1>` fill it. A client-facing server expects an outer one from a client (§7). An inner one is what it forwards to its backend server in split mode (§3.1, §3.2, §7.1, §7.2), so it can be met in the clear between the two, where the RFC leaves the protection of the channel out of scope (§10.1). Sight reads a hello with an inner one as malformed and gives it no name. When the extension is present, the summary says so (`offersEncryptedClientHello`) and gives the server name as it is on the wire, lowercased and without a final dot, like any other: the parser reports what is on the wire, not a conclusion about it. See §5 for what the name then means.
- **application_layer_protocol_negotiation** (type 16, RFC 7301 §3.1): a list of at least 2 bytes that fills the extension, of names of at least 1 byte. Names of printable ASCII without spaces (0x21 to 0x7E) are kept, up to 8; the rest, such as GREASE values, are counted.
- **supported_versions** (type 43, RFC 8446 §4.2.1): a list of 2 to 254 bytes of two-byte versions that fills the extension. The highest version offered is the highest value whose first byte is 3, the TLS 1.x family; other values, GREASE values and old draft numbers among them, name no version here. When the extension is present the legacy version is not used for negotiation (§4.2.1), so it is used only when the extension is absent.

## 5. What these parsers cannot see

These are limits of the method, and the interface states them rather than covering them (`security-privacy.md` §3):

- **Encrypted DNS** (DNS over TLS, HTTPS or QUIC) carries no answer Sight can read.
- **QUIC**, HTTP/3 among it: its ClientHello is inside QUIC's own protection. Reading it is later work (M4-02).
- **TLS that starts later in a connection**, after a plain-text exchange such as STARTTLS, is not read: only the first bytes are.
- **A connection through an HTTP proxy** is a case of TLS that starts later in a stream, and is not read for the same reason.
- **Multicast DNS** is not served. A message with no question is not used, and answers whose class carries the cache-flush bit are skipped.
- **Addresses in other record types** are not read, HTTPS records among them. Only A and AAAA records of class IN give addresses.
- **The version actually negotiated** is in the server's reply, which these parsers do not read. The summary gives the highest version offered.
- **Whether a name beside Encrypted Client Hello is the destination.** When the extension is present, the name on the wire is either the real destination, because the client only signals that it supports ECH (a GREASE extension, RFC 9849 §6.2), or a public cover name, because the hello is really encrypted (§6.1). Real ECH is designed to be hard to tell apart from GREASE for an observer that does not know the server's ECH configuration and keeps state for each connection only (§10.10.4). The RFC leaves some differences out of scope, among them the configuration id and the outer server name; these parsers draw no conclusion from them. Part 2 decides what to say using the connection's own name and the DNS answers seen; where it cannot tell, the words must say "may".
- **An error code in the EDNS record** (RFC 6891 §6.1.3) is carried in the additional section, which is never read. A response whose header code is 0 but whose extended code is an error is read as code 0.
- **An old hello with an empty extensions block** is malformed, since RFC 8446 §4.1.2 gives the block at least 8 bytes. Such a hello carries no server name either way.
- **Several DNS messages in one TCP stream** are the caller's to split, using TCP's two-byte length, before each is read.

## 6. How it is tested

The tests are in `Packages/SightNet/Tests/SightNetTests/NameSources/`. Every input is built in code by `DNSMessageBuilder` and `ClientHelloBuilder`, from names and addresses reserved for examples and documentation (`example.com`, `.example`, 192.0.2.0/24, 198.51.100.0/24, 203.0.113.0/24, 2001:db8::/32). No capture file and no outside test vector is used.

### 6.1 One rule at a time

Each rule has a passing input and a failing one that differs from it in that one thing: `DNSAnswerParserTests`, `DNSAnswerLimitTests`, `DNSNameTests`, `TLSClientHelloParserTests` and `TLSClientHelloFramingTests`. Compression pointers are tried forward, to themselves, back to the labels they end, pointing at each other and into the header.

### 6.2 Cuts and length fields

`NameSourceBoundaryTests` cuts every valid message at every byte. A DNS message cut anywhere is "cut short", or with the truncation bit set gives a smaller answer. A hello cut anywhere needs more bytes, and how many is tested in §6.6. Every length and count field the builders write is set to 0, 1, its largest value and one past what is left. Nothing traps, every answer is the same when read twice, and a field that claims more than is left is never read as if it fit.

### 6.3 More bytes never change a definite answer

Every hello the boundary tests build, valid or broken (each length field set to 0, a byte flipped every seventh byte), is read at every prefix. Once one prefix gives a definite answer, every longer prefix gives the same.

### 6.4 Seeded random tests

There is no fuzzing toolchain, and none is added (`security-privacy.md` §5 item 7). `NameSourceFuzzTests` is a seeded random test in Swift Testing that runs with every test run. Each input comes from its own seed, and a failure names that seed.

- **Inputs.** For DNS: nine in ten are valid messages from the corpus with one to three changes, three in four of them aimed at the answer section: a flipped bit, a byte set to a boundary value, a length field set to 0, 1, its largest, one either side of its own value or one past what is left, a cut, a splice from another message, a repeated or deleted stretch, inserted random bytes, or a compression pointer to anywhere. One in ten is random bytes, half of them behind a plausible header. For TLS: the same changes to hellos from the corpus, valid hellos split into records of random sizes and then sometimes changed, and random bytes, half of them behind a plausible record header.
- **Checks.** Nothing traps. Each answer is the same twice, and the same when the input is read as a span in the middle of a larger buffer. A name follows the rule, checked against a separate copy of the rule in the tests. Counts and lists stay within their limits, a time to live never has its top bit set, and a name is never both given and counted as unusable. For TLS, each input is also read at three random prefixes, shortest first, and a definite answer may not change.
- **Depth.** Each test reports how far the changed inputs got, and fails if too few get far. A DNS message got past the framing if the same bytes with an answer count of 0 read as an answer, so the parser went on into its records; it reached the deepest level if it gave an answer read from at least one record. A hello got past the framing if its reading came from its body, and reached the deepest level if it was read to its end or failed inside its extensions.
- **Running longer.** `SIGHT_FUZZ_SEED` sets the first seed (default 0) and `SIGHT_FUZZ_COUNT` the number of inputs. To repeat one failing input, set the seed it names and a count of 1.

| | DNS answers | ClientHellos |
|---|---|---|
| Default count | 60,000 | 12,000 |
| Time in a debug build, every test running | about 2 s | about 2 s |
| Changed inputs past the framing | 66% | 47% |
| Changed inputs at the deepest level | 13% | 34% |

**Long run.** 10,000,000 inputs for each parser from seed 20261210, in a release build on Apple silicon, both tests at once, on the code of part 1's parsers: DNS in 57.0 s and ClientHellos in 69.6 s. Nothing trapped and no check failed. Every outcome was reached but two of the DNS parser's, `tooLarge` (no input was made that large) and `tooManyPointerJumps`; each has its own test.

Once the parser said how many more bytes it needs, the ClientHello run was repeated on that code, from the same seed, with the test that follows the count (§6.6) beside it, both at once: 10,000,000 inputs each, in 84.5 s and 109.3 s. Nothing trapped and no check failed. Every outcome of the parser was reached; 46.4% of the changed inputs got past the framing and 33.7% reached the deepest level. The 30,000,000 callers read 55,850,602 times in all, at most 13 times from the first byte, and for 4,177,959 inputs the answer came from a whole message, so a caller had to come to rest exactly where it first came.

### 6.5 Breaking each check

Each check in the two parsers was broken once, in a copy, and the tests run: 106 changes in all, by a script kept out of the repository. The first run found checks no test caught; each got a test, or was removed where it could never fail, and is listed here as it stands now. A review then broke six parts of checks that the first run had broken only as a whole, and found six no test caught: the last letter of each case, one byte in the printable range, one part of the truncation rule, one part of the class rule and one bound of a jump. Each got a test, seen failing against its change. When the parser came to say how many more bytes it needs (§4.2), the four changes to the code that count touched were made again: one that changed no answer before now changes the count, and is caught.

- **97 are caught** by a named test. Eight are caught because the read past the checked length stops the process at the span's own bounds check; the test running then is named.
- **3 could never fail**, so the check was removed: the "usable owner" tests on addresses and on links (a name in the chain is always usable, so an owner equal to one is too), and a cap on where a record starts before the hello's length is known (the length is known within four bytes, and from then on every record is held to the limit).
- **6 change no answer.** Three are backed by a later check that gives the same answer, and are kept because they say what is meant; one only saves work; two are the limit on addresses, which no message can reach since 64 records are read and each address is a record.

| Check broken | Caught by |
|---|---|
| One-byte read: what is left not checked | The span's own bounds check stopped the process, in: every TLS length field set to 0, 1, its largest value or one past what is left reads safely |
| Two-byte read: one byte too few accepted | The span's own bounds check stopped the process, in: with the truncation bit set, the records that arrived whole are given |
| Four-byte read: one byte too few accepted | The span's own bounds check stopped the process, in: with the truncation bit set, the records that arrived whole are given |
| A stretch of bytes: what is left not checked | The span's own bounds check stopped the process, in: with the truncation bit set, the records that arrived whole are given |
| Skipping bytes: what is left not checked | every TLS length field set to 0, 1, its largest value or one past what is left reads safely |
| Letters not lowercased | the asked name is given in lowercase; the same CNAME record twice is one link |
| Underscore refused | underscores and hyphens are part of a usable name; a name of letters, digits, hyphens, underscores and dots between labels is given |
| Capital Z not lowercased | every byte in a DNS label is kept, lowercased, or makes the name unusable; every byte in a server name follows the same rule, and the dot separates labels |
| Small z refused | every byte in a DNS label is kept, lowercased, or makes the name unusable; every byte in a server name follows the same rule, and the dot separates labels |
| `*` accepted | a name with any other byte, an empty label or past DNS's lengths is counted, never given; an asked name with any other byte is not used |
| Name over 253 bytes accepted | a name with any other byte, an empty label or past DNS's lengths is counted, never given |
| Empty label accepted | a name with any other byte, an empty label or past DNS's lengths is counted, never given |
| Label of 64 bytes accepted | a name with any other byte, an empty label or past DNS's lengths is counted, never given |
| Empty last label accepted | a name with any other byte, an empty label or past DNS's lengths is counted, never given |
| Final dot dropped | the server name is lowercased and its final dot is kept |
| Final dot refused | the server name is lowercased and its final dot is kept |
| DNS name: length byte read past the field | The span's own bounds check stopped the process, in: with the truncation bit set, the records that arrived whole are given |
| DNS name: the root counted as usable | the root as the asked name is not used; random and changed DNS messages never trap, read the same twice and give only usable names |
| DNS name: label read one byte past the field | The span's own bounds check stopped the process, in: with the truncation bit set, the records that arrived whole are given |
| DNS name: pointer's second byte not checked | The span's own bounds check stopped the process, in: every valid DNS answer reads, and every cut of one is cut short or, if truncated, a smaller answer |
| Pointer may point anywhere before itself | a pointer back to the labels it ends is malformed, so a loop through a label cannot form |
| Pointer into the header accepted | a pointer in the question can only point into the header; a pointer into the header is malformed |
| 128 pointer jumps accepted | a name may follow 127 pointers, and not 128 |
| Name's end set one byte early after a pointer | labels that end in a pointer join the name pointed to; two pointers that point at each other are malformed |
| Labels a pointer leads to may run to the message's end | a pointer to labels that run into the name that points to them is malformed |
| Such labels reported as the field's error | a pointer to labels that run into the name that points to them is malformed |
| Labels after a jump held to the pointer's place, not to the start of the labels it ends | labels a pointer leads to may not run into the labels that point to them, even to a zero byte there |
| Start of each run not moved on a jump | a pointer back to the labels it ends, after a first jump, is malformed |
| Name of 256 bytes accepted | a name of 255 bytes on the wire is read, and one of 256 is malformed |
| DNS label bytes not held to the name rule | an asked name with any other byte is not used; a CNAME target that breaks the name rule ends the chain and is counted |
| Label type `10` read as a pointer | the two reserved label types are malformed |
| Message of 65,536 bytes accepted | a message of 65,535 bytes is read, and one byte more is refused |
| Header shorter than 12 bytes not refused first | fewer than twelve bytes is cut short, whatever the flags that arrived say |
| Queries used | a query is not used, and the same message as a response is; random and changed DNS messages never trap, read the same twice and give only usable names |
| Opcode read with the wrong mask | only a standard query's response is used |
| Response code read with a three-bit mask | a response with an error code is not used |
| Several questions accepted | exactly one question is used |
| Wrong bit read as truncation | an A record for the asked name gives its address and time to live; every DNS length field set to 0, 1, its largest value or one past what is left reads safely |
| Question of another class used | only a question of class IN is used |
| Asked name that breaks the rule used | the root as the asked name is not used; an asked name with any other byte is not used |
| More than 64 records read | the record after the first 64 is not examined, and the limit is flagged |
| Cut answer section accepted without the truncation bit | every DNS length field set to 0, 1, its largest value or one past what is left reads safely; with the truncation bit clear, a cut answer section is malformed |
| Truncation bit forgives every error, not only a cut | with the truncation bit set, only a cut is forgiven, and any other error is still an error |
| Record limit not flagged | the record after the first 64 is not examined, and the limit is flagged |
| Time to live with its top bit kept | a time to live with its top bit set counts as zero; random and changed DNS messages never trap, read the same twice and give only usable names |
| Records of another class used | an address of the wrong length in another class is skipped; a record of another class or type is skipped by its stated length |
| CNAME of another class followed | a CNAME of another class is not followed, and is skipped by its stated length |
| Address data of any length accepted | an address of the wrong length is malformed |
| CNAME name shorter than its data accepted | a CNAME whose name does not fill its data is malformed |
| CNAME name read past its data before the check | Survived. Equivalent: the check that the name ends where its data ends gives the same answer |
| Address's time to live ignores its links | the same CNAME record twice is one link; the time to live through links is the smallest on the way |
| Repeated address keeps the last time to live | the same address twice is kept once, with the smaller time to live |
| 65th address kept | Survived. Equivalent: each address is its own record and 64 records are read, so no message holds a 65th address; the check stays as a second bound |
| Address limit not flagged | Survived. Equivalent: the same; the records limit is flagged first |
| Two CNAME targets for one name accepted | two CNAME records with different targets for one name are malformed |
| CNAME target that breaks the rule followed | a CNAME target that breaks the name rule ends the chain and is counted |
| CNAME loop not refused | a CNAME chain that comes back to itself is malformed |
| 9th link followed | the ninth link is not followed, and the limit is flagged |
| Link's time to live not carried down the chain | the time to live through links is the smallest on the way |
| Repeated CNAME keeps the last time to live | the same CNAME record twice is one link, with the smaller time to live |
| Usable-owner test on addresses (removed: cannot fail) | Survived; the check could not fail, and was removed |
| Unusable owner not counted | a CNAME target that breaks the name rule ends the chain and is counted |
| Usable-owner test on links (removed: cannot fail) | Survived; the check could not fail, and was removed |
| Addresses used counted as skipped | an A record for the asked name gives its address and time to live; addresses are followed through CNAME links from the asked name |
| Record start held to the limit before the length is known (removed: cannot fail) | Survived; the check could not fail, and was removed |
| Hello not ending at its record's end accepted | bytes in the hello's last record after the hello are malformed; random and changed hellos never trap, read the same twice, and a definite answer never changes |
| Five bytes over the limit accepted | a stated hello length of up to 2^24 - 1 is too large as soon as it is read; a hello that fills one full record is read, and one byte more is too large |
| Incomplete record copied whole | Survived. Equivalent: it saves work and changes no answer, nor the count, which takes the bytes of a record that have arrived from the input, not from what was copied |
| Incomplete record not answered at once | in a hello in one record, the count is exactly the bytes still missing once its header has arrived; with fewer bytes than the count, no hello and no fault in its body come, in a built or broken hello. Before the count it changed no answer, since the next record's header is then past the end, which needs more bytes; now the count it gives is too high |
| Later record of another type accepted | another record type before the hello is complete is malformed; random and changed hellos never trap, read the same twice, and a definite answer never changes |
| Record major version below 3 accepted | a handshake record whose version is not 3.x is not TLS after two bytes |
| Empty record accepted | a later record must be 3.x, not empty and not longer than 2^14 bytes; an empty record is malformed, and a record longer than 2^14 bytes too |
| Record over 2^14 bytes accepted | an empty record is malformed, and a record longer than 2^14 bytes too; a later record must be 3.x, not empty and not longer than 2^14 bytes |
| Handshake type not checked | a handshake that is not a client hello is not TLS after six bytes; a refusal can come before the count |
| Hello shorter than its fixed fields not refused first | a hello shorter than its fixed fields is malformed |
| Later record's type reported as not TLS | another record type before the hello is complete is malformed; random and changed hellos never trap, read the same twice, and a definite answer never changes |
| Sixth byte read before it arrived | The span's own bounds check stopped the process at the first reading of five bytes, in: a handshake that is not a client hello is not TLS after six bytes |
| Session id of 33 bytes accepted | a session id of 32 bytes is read, and 33 is malformed |
| Odd cipher suite length accepted | one cipher suite is read, and none or an odd length is malformed |
| No cipher suite accepted | one cipher suite is read, and none or an odd length is malformed |
| No compression method accepted | one compression method is read, and none is malformed |
| One stray byte after the methods ignored | an extensions block of 8 bytes is read, and one of 7 or one that does not fill the hello is not |
| Extensions block under 8 bytes accepted | an extensions block of 8 bytes is read, and one of 7 or one that does not fill the hello is not |
| Extensions after the block's stated end accepted | an extensions block of 8 bytes is read, and one of 7 or one that does not fill the hello is not |
| Repeated extension accepted | a repeated server name, ALPN, supported versions or ECH extension is malformed |
| Server name list not filling its extension | the server name extension holds exactly one host_name entry; every TLS length field set to 0, 1, its largest value or one past what is left reads safely |
| Server name of another type accepted | the server name extension holds exactly one host_name entry |
| Empty server name accepted | the server name extension holds exactly one host_name entry |
| Second server name entry ignored | the server name extension holds exactly one host_name entry |
| Unusable server name not counted | a name with any other byte, an empty label or past DNS's lengths is counted, never given |
| Empty ALPN list accepted | the ALPN extension is a list of non-empty names that fills it |
| Empty protocol name accepted | the ALPN extension is a list of non-empty names that fills it |
| Ninth protocol name kept | printable protocol names are kept, at most eight, and the rest counted |
| Protocol name with a space kept | printable protocol names are kept, at most eight, and the rest counted; random and changed hellos never trap, read the same twice, and a definite answer never changes |
| Protocol name with DEL (0x7F) kept | a protocol name is kept only if every byte is 0x21 to 0x7E, so not the space or DEL |
| Versions list over 254 bytes accepted | Survived. Equivalent: a one-byte length over 254 is 255, which is odd and refused |
| Odd versions list length accepted | Survived. Equivalent: the two-byte reads that follow fail on an odd length |
| Empty versions list accepted | the supported versions extension is a list of two-byte versions that fills it |
| Versions list not filling its extension | the supported versions extension is a list of two-byte versions that fills it |
| Values outside TLS 1.x taken as versions | without supported versions the legacy version is the highest; the highest version comes from supported versions, outside the TLS 1.x family ignored |
| Inner ECH extension accepted | the ECH extension is an outer one that its fields fill |
| Empty ECH payload accepted | the ECH extension is an outer one that its fields fill |
| ECH fields not filling the extension | the ECH extension is an outer one that its fields fill |
| ECH fixed fields one byte short | a hello with Encrypted Client Hello and no server name is still flagged; a repeated server name, ALPN, supported versions or ECH extension is malformed |
| Legacy version used over supported versions | the highest version comes from supported versions, outside the TLS 1.x family ignored |
| Extension running past the block reported as the block's error | an extension whose data runs past the block is malformed; random and changed hellos never trap, read the same twice, and a definite answer never changes |

The rows on names were found against the parsers' own copy of the name rule, which M2-09 replaced with `HostName` (§2.3); two of the tests named here changed with it ("the server name is lowercased and its final dot is dropped", and the unusable names now include one read as an address). Breaking each check of the single rule is recorded with it (`destinations.md` §2). A dot let into a DNS label, the one check the DNS parser keeps for itself, is caught by "an asked name with any other byte is not used" and by the seeded random test.

### 6.6 How many more bytes

`TLSClientHelloCountTests` and a second seeded random test check the count of §4.2. The tests were written before the count: with a count of 1 everywhere, every test of its value failed, and the tests of its soundness passed, as they should, since 1 is always sound; they were seen failing against the changes below.

- **It is sound.** The inputs are every hello the corpus builds and the shortest one there can be (a 45-byte message), each in one record and in 18 splits around 45 bytes and the two headers; the largest hellos that fit the limit; and every broken hello of §6.2 and §6.3 (each length field set to 0, 1, its largest value and one past what is left, and a byte changed every seventh); all read at every prefix up to 3,000 bytes, and at a sample of longer inputs. Then 60 hellos split at random, read near the start of each record and at every 17th byte. Each count is at least 1. When the answer for the whole input was read from a whole message, a hello or a fault in its body, no prefix asks for more than reach the shortest prefix that gives that answer: so no shorter extension holds a whole hello. For a valid hello, the prefix extended by exactly the count of its own bytes needs more again, or is the hello.
- **It is the fewest.** For a hello in one record, the count is exactly the bytes still missing once its header has arrived, and 50 less those that have arrived before. For a split hello, it is what §4.2's table gives, worked out from the hello's layout without the parser. And after every prefix where no length has partly arrived, a hello of exactly that many more bytes is built without the parser, the records so far, the rest of the record being read and the rest of the message in one more record, and the parser reads it as a hello. Where a length has partly arrived, the tests check that this is the only reason none was built.
- **A caller that follows it.** A caller that starts with 0, 1 or 6 bytes and waits each time for the count reads every hello above at most 60 times, comes to the same answer as reading it whole, and never waits past its end. On the review's hello of 16,050 bytes in one-byte records it reads 38 times (§7).
- **Past the limit.** Two inputs that cannot fit, one with its length known and one with three one-byte records before a record of 2^14 bytes, ask for up to 5 and 18 bytes past the limit, and each is refused before the count is reached.
- **Seeded random.** `NameSourceFuzzTests` reads the inputs of §6.4 again, and from the first byte and from two random cuts follows the count. Every count is at least 1 and at most 18 bytes past the limit, the caller reads at most 60 times, and when the input's answer was read from a whole message the caller comes to rest exactly where that answer first comes, never past it. It honours `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT`, and takes about 3 s in a debug build with its default 12,000 inputs.

**Breaking the count.** The count was broken one way at a time, in the parser itself, and every SightNet test run; the script is kept out of the repository. First one byte more and one fewer in each of the six states it is computed in, then each of its terms. All 26 changes were caught. A count one byte too high in a record's header, or in a first record shorter than 45 bytes, was first caught only by the tests of its exact value: no hello built was as short as a hello can be, so a sound count had room. The shortest hello was then added to the inputs, and the tests of soundness catch both.

| Count broken | Caught by |
|---|---|
| In a record's header, the length not known: one more | with fewer bytes than the count, no hello and no fault in its body come, in a built or broken hello; before the first record's header has arrived, the count is the shortest hello's 50 bytes less those |
| In a record's header, the length not known: one fewer | before the first record's header has arrived, the count is the shortest hello's 50 bytes less those; in a split hello, the count is the message bytes missing, and a header if this record cannot end it |
| In a record's header, the length known: one more | with fewer bytes than the count, no hello comes, in hellos split at random; a caller that waits for the count each time reads the reviewer's hello again at most 60 times |
| In a record's header, the length known: one fewer | in a split hello, the count is the message bytes missing, and a header if this record cannot end it; a hello the count more bytes long is built after every prefix where no length has partly arrived |
| In a record that can end the message, the length not known: one more | in a hello in one record, the count is exactly the bytes still missing once its header has arrived; with fewer bytes than the count, no hello and no fault in its body come, in a built or broken hello |
| In a record that can end the message, the length not known: one fewer | in a hello in one record, the count is exactly the bytes still missing once its header has arrived; a refusal can come before the count |
| In a record that cannot end the message, the length not known: one more | with fewer bytes than the count, no hello and no fault in its body come, in a built or broken hello; in a split hello, the count is the message bytes missing, and a header if this record cannot end it |
| In a record that cannot end the message, the length not known: one fewer | in a split hello, the count is the message bytes missing, and a header if this record cannot end it; a hello the count more bytes long is built after every prefix where no length has partly arrived |
| In the record that ends the message, the length known: one more | in a hello in one record, the count is exactly the bytes still missing once its header has arrived; random and changed hellos ask for a byte or more, and a caller waiting for it never passes a hello |
| In the record that ends the message, the length known: one fewer | in a hello in one record, the count is exactly the bytes still missing once its header has arrived; with fewer bytes than the count, no hello and no fault in its body come, in a built or broken hello (a count of 0) |
| In a record that does not end the message, the length known: one more | with fewer bytes than the count, no hello comes, in hellos split at random; random and changed hellos ask for a byte or more, and a caller waiting for it never passes a hello |
| In a record that does not end the message, the length known: one fewer | in a split hello, the count is the message bytes missing, and a header if this record cannot end it; a hello the count more bytes long is built after every prefix where no length has partly arrived |
| What a header lacks left out | before the first record's header has arrived, the count is the shortest hello's 50 bytes less those; in a hello in one record, the count is exactly the bytes still missing once its header has arrived |
| A whole header counted though part of it has arrived | before the first record's header has arrived, the count is the shortest hello's 50 bytes less those; with fewer bytes than the count, no hello and no fault in its body come, in a built or broken hello |
| In a header, the message bytes in whole records not taken off | with fewer bytes than the count, no hello and no fault in its body come, in a built or broken hello; a caller that waits for the count each time reads the reviewer's hello again at most 60 times |
| The shortest message taken as 46 bytes | before the first record's header has arrived, the count is the shortest hello's 50 bytes less those; a refusal can come before the count |
| The shortest message taken as 44 bytes | before the first record's header has arrived, the count is the shortest hello's 50 bytes less those; in a hello in one record, the count is exactly the bytes still missing once its header has arrived |
| Before the handshake length, the bytes of the records whose length has arrived not counted | in a hello in one record, the count is exactly the bytes still missing once its header has arrived; a count past the limit comes only for a hello that cannot fit, refused before the count is reached |
| The stated length not used once it has arrived | in a split hello, the count is the message bytes missing, and a header if this record cannot end it; a caller that waits for the count each time reads the reviewer's hello again at most 60 times |
| In a record, the next record's header never added | in a split hello, the count is the message bytes missing, and a header if this record cannot end it; a hello the count more bytes long is built after every prefix where no length has partly arrived |
| In a record, the next record's header always added | in a hello in one record, the count is exactly the bytes still missing once its header has arrived; with fewer bytes than the count, no hello and no fault in its body come, in a built or broken hello |
| In a record, the next header added also when the record ends the message | in a hello in one record, the count is exactly the bytes still missing once its header has arrived; a refusal can come before the count |
| In a record, the bytes of it that have arrived not taken off | in a hello in one record, the count is exactly the bytes still missing once its header has arrived; with fewer bytes than the count, no hello comes, in hellos split at random |
| In a record, only the bytes copied taken off | with fewer bytes than the count, no hello and no fault in its body come, in a built or broken hello; random and changed hellos ask for a byte or more, and a caller waiting for it never passes a hello |
| In a record, before the handshake length, only the records before it counted | in a hello in one record, the count is exactly the bytes still missing once its header has arrived; a count past the limit comes only for a hello that cannot fit, refused before the count is reached |
| A first record whose fragment has not started taken as a header partly arrived | in a hello in one record, the count is exactly the bytes still missing once its header has arrived; a hello the count more bytes long is built after every prefix where no length has partly arrived |

## 7. What a reading costs

Mean time of one reading in a release build on Apple silicon, from `NameSourceCostTests` (`SIGHT_MEASURE=1 swift test -c release --filter NameSourceCost`). The figures are the lower of two runs, each test run alone (`--filter "reading DNS answers"`, then `--filter "reading ClientHellos"`); on a busier machine the same inputs measured up to two and a half times as long.

| Input | Bytes | One reading |
|---|---|---|
| DNS, typical: two CNAME links, an A and an AAAA | 200 | 1.7 µs |
| DNS: 8 links of long names, then A records whose 252-byte owners differ from every name in the chain only near their end, as many as fit | 19,276 | 0.102 ms |
| DNS: the same, with 55 A records whose owners all point to one such name | 5,524 | 0.103 ms |
| DNS: 63 A records whose owners each reach a 255-byte name through 127 pointers | 1,543 | 0.086 ms |
| DNS: 8 links of names of 127 labels, then 54 repeats of the last link, whose owner and target each take 127 pointers | 5,715 | 0.174 ms |
| ClientHello, typical: browser-like, with GREASE, a 1,216-byte key share and ECH | 1,689 | 2.6 µs |
| ClientHello, typical but its last byte (need more bytes) | 1,688 | 0.13 µs |
| ClientHello: one full record of 4,062 empty extensions | 16,387 | 16 µs |
| ClientHello: 8,000 one-byte protocol names | 16,118 | 15 µs |
| ClientHello: 2,525 records of one byte each | 15,150 | 11 µs |

The DNS rows were measured again for M2-09, alongside the code before it on the same machine, the lower of two runs each: checking every name against the whole host-name rule (§2.3), each name's labels joined by dots in one copy, made a typical answer 1.7 µs against 1.5 µs, and the rows of long names 15 to 35 per cent slower (the worst, 0.174 ms against 0.147 ms). The ClientHello rows did not change beyond the noise.

The worst DNS input found costs about 0.17 ms (the last DNS row). A review found it: a chain of the longest links the limit allows, of the longest names a message can hold (127 labels, 255 bytes), then repeats of the last link up to the limit on records, each repeat's owner and target reached through 127 pointers. Each name is read in full, and each is compared in full with the names of the chain, since the names differ only in their last label. With the earlier limits of 256 records and 16 links the same input cost 0.73 ms, measured the same way on the same machine, which is why the limits were lowered. A program that sends itself such answers can spend that much of the filter's time on each; `NameSourceCostTests` builds this input from the limits, so it follows them if they change. The worst ClientHello found costs 16 µs. A first measurement found 276 µs for 8,000 protocol names, from making a buffer for each name; names are now checked in place and copied only when kept.

**Reading a hello again as its bytes arrive.** The network filter will hold a connection's first bytes and read them again from the start each time more arrive, so what a hello costs is the sum of its readings. A review measured 89 ms, on its own machine, for reading after every byte a hello of 16,050 bytes sent in one-byte records; that cost grows with the square of the hello's size. A caller that waits each time for the count (§4.2) reads it 38 times. From `NameSourceCostTests` (`--filter "reading a hello again"`), each reading of a view of the first bytes with no copy, the lower of two runs:

| Input | Bytes | After every byte | Waiting for the count |
|---|---|---|---|
| The review's hello: 2,675 records of one byte | 16,050 | 16,050 readings, 126 ms | 38 readings, 0.41 ms |
| As many one-byte records as fit the limit, 2,731 | 16,386 | 16,386 readings, 102 ms | 38 readings, 0.38 ms |
| Typical: browser-like, one record | 1,689 | 1,689 readings, 0.28 ms | 3 readings, 3.4 µs |

In one-byte records each byte of the message takes six bytes of input, so each count brings about a sixth of the message bytes still missing, and what is missing shrinks by about a sixth each time. The readings grow with the logarithm of the hello's size, and the bytes read with its size times that logarithm. Across the long seeded run, a caller from the first byte read at most 13 times (§6.4).

These figures, and the ClientHello rows above measured again with the count, were taken while the machine was busier than for the rows above: the DNS parser, which the count did not touch, measured about a tenth slower (1.7 µs for the typical answer, 0.16 ms for the worst), and the ClientHello rows by about as much (2.9 µs for the typical hello, 0.16 µs for its last byte, 18 µs for one full record of empty extensions, 16 µs for 8,000 protocol names, 12 µs for 2,525 one-byte records). The table above keeps the earlier figures, measured on one day.

## 8. Sources

Every constant, width and length rule was checked against the IETF's published text, read from rfc-editor.org and datatracker.ietf.org, and each is cited where it is used. No implementation's source code was read.

| Document | Used for |
|---|---|
| RFC 1035 | Header, question and record layout, type and class numbers, label and name lengths, compression, TCP framing |
| RFC 2181 | Time to live (§8), one CNAME per name (§10.1), label lengths (§11), truncation (§9) |
| RFC 3596 | AAAA: type 28, 16 bytes |
| RFC 6891 | Only what to skip: the OPT record is in the additional section, extended label types, the extended error code |
| RFC 8446 | Records, handshake header, ClientHello layout, vectors, extension rules, supported_versions |
| RFC 6066 | server_name |
| RFC 7301 | ALPN |
| RFC 9849 | Encrypted Client Hello, published in March 2026 from draft-ietf-tls-esni |

RFC 8701 (GREASE) was not read. The version rule in §4.4 does not depend on it: it keeps only values whose first byte is 3.

## 9. For part 2

What the table of recent answers and the choice of a flow's name will take from here:

- **From each DNS answer:** the asked name, each address with its time to live, and whether the message was truncated. The table is keyed by address and bounded, and an entry lasts no longer than its time to live. A DNS answer's name source is `NameSource.dnsAnswer`.
- **From each hello:** the server name as it is on the wire, lowercased and without a final dot, which passed the host-name rule when it was read (§2.3), with source `NameSource.tlsClientHello`, and whether the hello offers Encrypted Client Hello. When it does, the name is the destination or a cover name, and the hello is designed to make that hard to tell (§5): part 2 decides from the connection's own name and the DNS answers seen, and where it cannot tell, the words say the name "may" be hidden (NET-7). A hello whose name was unusable, a malformed hello, "not TLS" and "too large" give no name; which of them are reasons the person reads is part 2's choice.
- **Not decided here:** which process's answers may name which flows, how long an entry is kept past its time to live, and the words for each reason, which belong to the copy guide.
