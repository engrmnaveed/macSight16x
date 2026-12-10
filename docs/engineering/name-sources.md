# Name sources: reading DNS answers and TLS ClientHellos

How 16x Sight reads a destination's name from the bytes a program exchanges: the answer to its DNS question, and the server name in the first message of its TLS connection. Ticket M2-08, NET-5 and NET-7. This document covers the first part of the ticket, the two parsers. The second part, a table of recent answers and the choice of a flow's name with its "name hidden" reasons, adds to it.

**Status:** the two parsers are in `Packages/SightNet/Sources/SightNet/NameSources/`, with their tests. Nothing calls them yet: no packet is captured and no flow is read for them until the network filter and part 2 wire them in.

## 1. What they are for

A destination's name comes from, in order (`architecture.md` §5.2): the flow's own remote host name; a recent DNS answer seen for the flow's address; the server name in the TLS ClientHello. The parsers here supply the second and the third.

| Parser | Reads | Gives |
|---|---|---|
| `DNSAnswerParser.parse(_:)` | One DNS message, without TCP's two-byte length | `DNSAnswerReading`: an answer (the asked name, and each address the message gives for it with its time to live), "not used" with a reason, or malformed with a reason |
| `TLSClientHelloParser.parse(_:)` | The first bytes a program sent on a TCP connection, which may not hold all of the hello yet | `TLSClientHelloReading`: not TLS, need more bytes, a summary, malformed with a reason, or too large |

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

A name leaves either parser only if every byte is an ASCII letter, digit, hyphen or underscore, with dots between labels. No label is empty or longer than 63 bytes, and the whole is at most 253 bytes without a final dot: the lengths DNS allows, so a name that breaks them cannot be looked up. ASCII letters are lowercased. Nothing else is changed: a name with any other byte is counted as unusable, and is never escaped, repaired or cut to fit. Everything else about a name, such as whether it is an address written as text or an internationalized name, belongs to the layer that matches names.

In a DNS message each label carries its own length, so a dot inside a label is a byte like any other and breaks the rule. A server name in TLS is dotted text: a final dot is kept as sent, and an empty label anywhere else breaks the rule. RFC 6066 §3 writes a host name without a trailing dot, so a final dot is a departure from it, and the name is given with it. The layer that compares names drops one final dot; the names DNS asked never have one.

### 2.4 Limits

| Constant | Value | Why |
|---|---|---|
| `nameWireBytes` | 255 | The longest name on the DNS wire (RFC 1035 §2.3.4, §3.1; RFC 2181 §11) |
| `nameTextBytes` | 253 | The same name as text, without a final dot |
| `labelBytes` | 63 | The longest label (RFC 1035 §2.3.4) |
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
- At most 16,389 bytes are examined, record headers included: one full record. A hello in one record always fits, and so does one split over several records while its headers and fragments together are no larger. A hello made of tiny records to make the reading slow does not: a hello of 2,731 bytes in one-byte records fits, one of 2,732 does not. Past the limit the answer is "too large", given as soon as the stated lengths show the hello cannot fit.

**More bytes never change a definite answer.** Every answer but "need more bytes" is decided from bytes already read, in the same order whatever follows, and is checked against the fewest bytes the hello could still need. The tests check this for every prefix of every hello they build (§6.3).

From a record that has not fully arrived, only what the handshake header still lacks is copied, since the hello cannot end inside it. So asking again as bytes arrive costs little.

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
- **encrypted_client_hello** (type 0xfe0d, RFC 9849 §5): an outer one, whose cipher suite (4 bytes), config_id (1), `enc<0..2^16-1>` and `payload<1..2^16-1>` fill it. A client-facing server expects an outer one from a client (§7). An inner one is what it forwards to its backend server in split mode (§3.1, §3.2, §7.1, §7.2), so it can be met in the clear between the two, where the RFC leaves the protection of the channel out of scope (§10.1). Sight reads a hello with an inner one as malformed and gives it no name. When the extension is present, the summary says so (`offersEncryptedClientHello`) and gives the server name as it is on the wire, with ASCII letters lowercased, like any other: the parser reports what is on the wire, not a conclusion about it. See §5 for what the name then means.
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
- **A server name written as an address**, such as `192.0.2.1`, follows the byte rule and is given, though RFC 6066 §3 does not allow addresses there. Recognizing it is left to the matching layer.
- **An old hello with an empty extensions block** is malformed, since RFC 8446 §4.1.2 gives the block at least 8 bytes. Such a hello carries no server name either way.
- **Several DNS messages in one TCP stream** are the caller's to split, using TCP's two-byte length, before each is read.

## 6. How it is tested

The tests are in `Packages/SightNet/Tests/SightNetTests/NameSources/`. Every input is built in code by `DNSMessageBuilder` and `ClientHelloBuilder`, from names and addresses reserved for examples and documentation (`example.com`, `.example`, 192.0.2.0/24, 198.51.100.0/24, 203.0.113.0/24, 2001:db8::/32). No capture file and no outside test vector is used.

### 6.1 One rule at a time

Each rule has a passing input and a failing one that differs from it in that one thing: `DNSAnswerParserTests`, `DNSAnswerLimitTests`, `DNSNameTests`, `TLSClientHelloParserTests` and `TLSClientHelloFramingTests`. Compression pointers are tried forward, to themselves, back to the labels they end, pointing at each other and into the header.

### 6.2 Cuts and length fields

`NameSourceBoundaryTests` cuts every valid message at every byte. A DNS message cut anywhere is "cut short", or with the truncation bit set gives a smaller answer. A hello cut anywhere needs more bytes. Every length and count field the builders write is set to 0, 1, its largest value and one past what is left. Nothing traps, every answer is the same when read twice, and a field that claims more than is left is never read as if it fit.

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

**Long run.** 10,000,000 inputs for each parser from seed 20261210, in a release build on Apple silicon, both tests at once, on the code as it stands: DNS in 57.0 s and ClientHellos in 69.6 s. Nothing trapped and no check failed. Every outcome was reached but two of the DNS parser's, `tooLarge` (no input was made that large) and `tooManyPointerJumps`; each has its own test.

### 6.5 Breaking each check

Each check in the two parsers was broken once, in a copy, and the tests run: 106 changes in all, by a script kept out of the repository. The first run found checks no test caught; each got a test, or was removed where it could never fail, and is listed here as it stands now. A review then broke six parts of checks that the first run had broken only as a whole, and found six no test caught: the last letter of each case, one byte in the printable range, one part of the truncation rule, one part of the class rule and one bound of a jump. Each got a test, seen failing against its change.

- **96 are caught** by a named test. Eight are caught because the read past the checked length stops the process at the span's own bounds check; the test running then is named.
- **3 could never fail**, so the check was removed: the "usable owner" tests on addresses and on links (a name in the chain is always usable, so an owner equal to one is too), and a cap on where a record starts before the hello's length is known (the length is known within four bytes, and from then on every record is held to the limit).
- **7 change no answer.** Four are backed by a later check that gives the same answer, and are kept because they say what is meant; one only saves work; two are the limit on addresses, which no message can reach since 64 records are read and each address is a record.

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
| Incomplete record copied whole | Survived. Equivalent: it saves work and changes no answer |
| Incomplete record not answered at once | Survived. Equivalent: the next record header is then past the end, which needs more bytes |
| Later record of another type accepted | another record type before the hello is complete is malformed; random and changed hellos never trap, read the same twice, and a definite answer never changes |
| Record major version below 3 accepted | a handshake record whose version is not 3.x is not TLS after two bytes |
| Empty record accepted | a later record must be 3.x, not empty and not longer than 2^14 bytes; an empty record is malformed, and a record longer than 2^14 bytes too |
| Record over 2^14 bytes accepted | an empty record is malformed, and a record longer than 2^14 bytes too; a later record must be 3.x, not empty and not longer than 2^14 bytes |
| Handshake type not checked | a handshake that is not a client hello is not TLS after six bytes |
| Hello shorter than its fixed fields not refused first | a hello shorter than its fixed fields is malformed |
| Later record's type reported as not TLS | another record type before the hello is complete is malformed; random and changed hellos never trap, read the same twice, and a definite answer never changes |
| Sixth byte read before it arrived | The span's own bounds check stopped the process, in: every TLS length field set to 0, 1, its largest value or one past what is left reads safely |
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

## 7. What a reading costs

Mean time of one reading in a release build on Apple silicon, from `NameSourceCostTests` (`SIGHT_MEASURE=1 swift test -c release --filter NameSourceCost`). The figures are the lower of two runs, each test run alone (`--filter "reading DNS answers"`, then `--filter "reading ClientHellos"`); on a busier machine the same inputs measured up to two and a half times as long.

| Input | Bytes | One reading |
|---|---|---|
| DNS, typical: two CNAME links, an A and an AAAA | 200 | 1.5 µs |
| DNS: 8 links of long names, then A records whose 252-byte owners differ from every name in the chain only near their end, as many as fit | 19,276 | 0.078 ms |
| DNS: the same, with 55 A records whose owners all point to one such name | 5,524 | 0.078 ms |
| DNS: 63 A records whose owners each reach a 255-byte name through 127 pointers | 1,543 | 0.063 ms |
| DNS: 8 links of names of 127 labels, then 54 repeats of the last link, whose owner and target each take 127 pointers | 5,715 | 0.146 ms |
| ClientHello, typical: browser-like, with GREASE, a 1,216-byte key share and ECH | 1,689 | 2.6 µs |
| ClientHello, typical but its last byte (need more bytes) | 1,688 | 0.13 µs |
| ClientHello: one full record of 4,062 empty extensions | 16,387 | 16 µs |
| ClientHello: 8,000 one-byte protocol names | 16,118 | 15 µs |
| ClientHello: 2,525 records of one byte each | 15,150 | 11 µs |

The worst DNS input found costs about 0.15 ms (the last DNS row). A review found it: a chain of the longest links the limit allows, of the longest names a message can hold (127 labels, 255 bytes), then repeats of the last link up to the limit on records, each repeat's owner and target reached through 127 pointers. Each name is read in full, and each is compared in full with the names of the chain, since the names differ only in their last label. With the earlier limits of 256 records and 16 links the same input cost 0.73 ms, measured the same way on the same machine, which is why the limits were lowered. A program that sends itself such answers can spend that much of the filter's time on each; `NameSourceCostTests` builds this input from the limits, so it follows them if they change. The worst ClientHello found costs 16 µs. A first measurement found 276 µs for 8,000 protocol names, from making a buffer for each name; names are now checked in place and copied only when kept.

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
- **From each hello:** the server name as it is on the wire, with ASCII letters lowercased and a final dot kept, with source `NameSource.tlsClientHello`, and whether the hello offers Encrypted Client Hello. When it does, the name is the destination or a cover name, and the hello is designed to make that hard to tell (§5): part 2 decides from the connection's own name and the DNS answers seen, and where it cannot tell, the words say the name "may" be hidden (NET-7). A hello whose name was unusable, a malformed hello, "not TLS" and "too large" give no name; which of them are reasons the person reads is part 2's choice.
- **Not decided here:** which process's answers may name which flows, how long an entry is kept past its time to live, and the words for each reason, which belong to the copy guide.
