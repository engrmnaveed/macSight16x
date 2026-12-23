# The filter language

One language picks connections in the connections list (B5, X4) and packets in a recording (B11): the plain chips and the expert syntax of INS-6 are both filters in it. Ticket M4-03. This document covers its four pieces. The first is the parser, the value it parses into, the printer, the limits and errors, "Copy as filter", and the strict reader of address text it uses. The second is putting a filter to a record, and the match count (§11). The third is the capture scope: what a recording started from a filter may take in, and what is refused (§12). The fourth is what a filter reads of a decoded packet, and what a packet never gives away (§11.7).

**Status:** the code is in `Packages/SightCapture/Sources/SightCapture/Filter/` and `Scope/` beside it, and `Packages/SightNet/Sources/SightNet/AddressPrefix.swift` with `AddressTextReader.swift`, with their tests. Nothing in the app calls it yet.

Nothing here was taken from another tool's filter grammar or source (`CLAUDE.md` hard rule 14). It was written from this project's documents: INS-6, the B5, B11 and X4 frames, and the lead's rulings on the M4-03 plan and on its review.

Filter text is untrusted input. A person types it, pastes it from anywhere, or makes it with "Copy as filter" from names a program chose. The parser is written as if every input were made to break it.

## 1. A filter in a few lines

```
actor:claude-code host:*.github.com dir:out bytes:>1MB
actor:"Claude Code" sent:>100KB
verdict:held or verdict:stopped
host:registry.npmjs.org or protocol:dns
not (host:*.apple.com or address:17.0.0.0/8) duration:>=2min
```

- A term is `key:value`, or plain text. A comparison goes after the colon: `sent:>1MB`, never `sent > 1MB` or `sent>1MB`.
- Terms side by side must all match; `and` may be written too. `or` and `not` are words. Parentheses group.
- `not` binds tightest, then `and`, then `or`: `a b or c` is `(a b) or c`.
- A value in quotes is exact, capitals included. A value without quotes ignores the case of ASCII letters.
- A `*` in a value without quotes stands for any run of characters. `*.github.com` is github.com and everything under it.

## 2. Text and characters

The parser reads the text as Unicode scalars. Every position is counted in scalars from the start of the text.

**Separators**, outside quotes only: space, tab, line feed, carriage return.

**Reserved**, outside quotes: `( ) " \ < > = ! & | ,`. `(` and `)` group; `"` opens quoted text; `<` and `>`, each optionally followed by `=`, are a comparison only straight after a key's colon. `=` alone is never syntax. The rest mean nothing, and each is refused with a hint (§7).

**Hidden characters** (`FilterScalars.isHidden`) are never written raw, inside quotes or out. A filter writes them as `\u{…}` inside quotes. They are:

- general categories Cc (controls), Cf (format: direction marks, embeddings, overrides and isolates among them, and the interlinear annotation characters), Cn (unassigned, noncharacters included), Cs, Zl and Zp;
- every `White_Space` character other than the space: tab, line feeds, no-break spaces, U+3000 and the other wide and narrow spaces;
- every `Default_Ignorable_Code_Point`: zero-width spaces and joiners, U+FEFF, soft hyphen, variation selectors, tag characters, fillers;
- every `Bidi_Control` character (already within the above; named so the rule reads plainly);
- four that draw nothing of their own and are none of the above: U+2800, the blank Braille pattern; U+1D159, the musical null notehead; U+16FE4, the Khitan small script filler, a filler as the Hangul fillers are; U+FFFC, the object replacement character, which stands for an embedded object and is drawn as one or not at all.

**Combining marks** (general categories Mn, Mc, Me) draw on the character before them. Raw, a mark must come right after a raw character of its own value. At the start of a bare word or value, at the start of quoted text, after a `*`, or after an escape, it would draw on the space, colon, quote, star or escape instead, so it is refused there (`markWithoutBase`) and written `\u{…}`.

The answers come from the running system's Unicode tables. The parser and "Copy as filter" ask the same functions, so what one refuses raw the other always escapes. So what the bar shows is what filters: a name that holds a direction override or a zero-width space shows its code, and no filter text can show itself in an order other than its own because of a hidden control.

**A bare word** is a run of scalars that are not separators, not reserved and not hidden. `and`, `or` and `not` in any ASCII case are keywords. A word with a colon is a keyed term: the scalars before the first colon are the key, which must be ASCII letters naming a key; everything after the colon is the value, colons included (`address:2001:db8::1`). A word is found to its end before it is judged, so a key name is judged as one whatever its length.

**Quoted text** runs from `"` to the next `"` that is not escaped. Inside it nothing is syntax: spaces, colons, parentheses, stars and the keywords are text. The escapes are exactly three: `\"`, `\\`, and `\u{` one to six hex digits `}` naming a Unicode scalar value (not a surrogate, at most U+10FFFF). Any other backslash is an error. Quoted text is never empty.

A quote may not start in the middle of a word (`ab"c"`), and quoted text must be followed by a separator, a parenthesis or the end (`"a"b` and `"a""b"` are errors). A value never runs into the next term without a space.

**Words are compared byte for byte.** Keys, keywords, units and the words a key takes (`out`, `tcp`, `held`, `none`, `1.3`) are compared as bytes with only ASCII capitals folded, never with `String` equality, under which the Kelvin sign is `K` and U+037E is `;`. Text that is not ASCII names none of them.

## 3. Grammar

Over the tokens of §2:

```
filter      = [ or ] ;                                   (* empty: every record matches *)
or          = and , { "or" , and } ;
and         = unary , { [ "and" ] , unary } ;            (* side by side is and *)
unary       = "not" , unary | primary ;
primary     = "(" , or , ")" | term ;
term        = keyed | plain ;
keyed       = key , ":" , [ relation ] , value ;         (* one token: nothing between its parts *)
relation    = ">=" | "<=" | ">" | "<" ;
value       = quoted | bare ;
plain       = quoted | bare word that is not a keyword and has no ":" and no "*" ;
quoted      = '"' , { raw | '\"' | '\\' | '\u{' , hex , [hex] , [hex] , [hex] , [hex] , [hex] , '}' } , '"' ;
key         = "actor" | "process" | "pid" | "session" | "host" | "address" | "port" | "dir" | "protocol"
            | "tls" | "verdict" | "rule" | "sent" | "received" | "bytes" | "duration" | "length" | "has" ;
```

Keys and keywords are read in any ASCII case and printed in lower case. The parser is a recursive descent with one token of lookahead and no backtracking (`FilterParser`).

**A colon standing apart from its key** (`sent :>1MB`, `actor : x`: a word that names a key, with or without a dash before it, separators, then a colon) is in no rule above, so it is refused. It is that key's colon, not the start of a term: the key's word was counted as a term, and the colon is not counted again (§6). Which error it is depends on what the term needs:

- Joining the colon to its key makes it a filter (`sent :1MB`, `sent :>1MB`): `looseComparison`, at the colon alone, one character.
- More of it is written apart (`sent : 1MB`, `actor : x`, `sent :> 1MB`, `sent :1 MB`), so that with only the colon joined it would be refused again: `looseComparison` over the whole term, from the key to its end.
- It is no filter however its parts are written: the error is what is wrong with it (§7). `host :>a` is `operatorNotAllowed`, `sent :` is `missingValue`.

A colon that starts a word anywhere else (`foo : x`, `:x`) is `notAKeyName`, at the colon alone; it starts text of its own, so it does count as a term.

## 4. Keys and values

C is the connections list, P a recording's packets. A key that does not belong to the subject the caller parses for is refused where it is written, and so is `has:` with such a key. That holds too when its colon or its comparison is written apart from it, when `=` stands where the colon goes, after a dash, or with a dash and any of these (`sent > 1MB`, `verdict=held`, `-verdict:new` and `-sent > 1MB` for packets): the key is refused, never how the rest is written. Only `has:` with a comparison is refused for the comparison first, since it takes none (`has > verdict`).

| Key | For | Value | Relations |
|---|---|---|---|
| `actor` | C P | text | `:` |
| `process` | C P | text | `:` |
| `pid` | C P | a whole number, 1 to 2,147,483,647 | `:` |
| `session` | C P | text | `:` |
| `host` | C P | a host name, `*.` and a host name, or quoted text | `:` |
| `address` | C P | an address, with an optional `/length` (§9) | `:` |
| `port` | C P | a whole number, 0 to 65,535 | all |
| `dir` | C P | `out`, `in` | `:` |
| `protocol` | C P | `ethernet` `arp` `ipv4` `ipv6` `icmp` `icmpv6` `tcp` `udp` `dns` `mdns` `dhcp` `tls` `http` `quic` | `:` |
| `tls` | C | `1.0` `1.1` `1.2` `1.3` (`FilterTLSVersion`), or `none` | all; `none` with `:` only |
| `verdict` | C | `in-scope` `allowed` `new` `noted` `held` `stopped` `stopped-by-you` `seen-only` | `:` |
| `rule` | C | text | `:` |
| `sent`, `received`, `bytes` | C | a size | all |
| `duration` | C | a duration | all |
| `length` | P | a size | all |
| `has` | C P | another key | `:` |
| plain text | C P | quoted text, or a bare word with no star | — |

"All" relations are `:` (equal), `:<`, `:<=`, `:>` and `:>=`. What each key reads of a record is in §11.2.

**Text** (`FilterText`). Quoted text is `exact`: it matches exactly those scalars, capitals included. Bare text with no star is `folded`: it matches with ASCII capitals folded (`A`–`Z` to `a`–`z`) and nothing else folded: no Unicode case folding, no normalization, so `é` as one scalar and `e` with U+0301 are different, and the Kelvin sign is not `K`. Bare text with stars is a `pattern`: the text between the stars in order, each star any run of characters, folded as above. A value of stars only is refused: `has:` says whether a name is known. Text is never compared with `String` equality, which treats canonically equivalent text as equal.

**Hosts** (`FilterHost`). A bare value is read by the observed rule (`HostName.init(_:)`: ASCII capitals folded, one final dot dropped, letters, digits, `-` and `_`, one label allowed, so `localhost` works) and is `name`. `*.` and a name is `domain`: that name and every name under it, on label boundaries (`HostName.isWithin`), the meaning a scope's domain entry already has. Any other star, or an address (`host:203.0.113.7`), is refused, the address with a hint to use `address:`. Quoted text is `quoted`, kept scalar by scalar: text that is a host name by the observed rule is compared by the host rule, which ignores ASCII case by its nature; other text, which no host name can be, is compared exactly with the observed name.

**Numbers** are ASCII digits; a zero before the others changes nothing in a port or a process number.

**Sizes** are decimal, as macOS shows storage and network sizes: digits, then optionally a dot and one to three digits, then optionally a unit `B`, `KB`, `MB`, `GB` or `TB` in any case (1; 1,000; 10⁶; 10⁹; 10¹²). No unit is bytes. The amount must be a whole number of bytes (`1.5` is refused, `1.5KB` is 1,500), and at most `UInt64.max`. No binary units. The unit follows the number with no space: `sent:>1 MB` would read as a number and a plain word, so it is refused (`unitApart`). Only a number as written here is one: dots and digits that are none (`sent:... MB`, `sent:1.2345 KB`) are a value the key cannot read (`badValue`), with a unit after them or not.

**Durations** are digits, then optionally a dot and one to three digits, then a unit `ms`, `s`, `min`, `h` or `d` in any case. The unit is required and follows with no space. The amount is held in whole milliseconds; a fraction of a millisecond is refused.

**Words** (`dir`, `protocol`, `verdict`, `tls`, `has`) are read in any ASCII case. Only text keys (`actor`, `process`, `session`, `rule`, `host`) take quotes; a quoted number, size, address or word is refused, so each value has one spelling.

**A dash** before a key, a group or quotes (`-host:x`, `-(a or b)`, `-"a"`) is refused with a hint to write `not`. A plain word may still start with a dash (`-x`).

## 5. The value, its printed form, and "the same"

`Filter(parsing:for:)` gives a `Filter`: the subject and a tree of `FilterNode` (`term`, `not`, `all` for and, `any` for or) over `FilterTerm` values. `all` and `any` hold two or more parts in written order and never directly hold one of their own kind: `a (b c)` is `all([a, b, c])`. A filter is made only by parsing. The values of the closed kinds (`FilterTLS` with `FilterTLSVersion`, `FilterVerdict`, `FilterProtocol`, `Direction`, `has:` keys) are each one the printer can write, by their types: a test prints and reads back every one.

`Filter.text` writes it in one form (`FilterPrinter`): keys and words in lower case; `and` as a space, except where the printer writes the word (below); `or` written; parentheses only around an `or` inside an `and` or a `not`, and an `and` inside a `not`; exact text quoted, with `"` and `\` escaped and every hidden character, and every combining mark that does not follow a character written as itself, as `\u{…}` in upper-case hex with no leading zeros; folded text and patterns bare; hosts in lower case with no final dot; addresses as `AddressPrefix.text` (§9); sizes and durations in their shortest exact form, of equally short forms one with no decimals and then the larger unit (`1KB`, `1500`, `100KB` not `0.1MB`, `1.5GB`, `60s`, `1.5h`, `30h`), zero duration as `0s`.

**Where the printer writes `and`.** Between two parts of an `and`, it writes the word instead of a space when the last scalar that sets a direction (a letter that is not a modifier letter, or a right-to-left scalar) before the space, or the first after it, is right-to-left, so the text cannot be shown with the parts on either side swapped (§14); and when the text before ends with a digit and the text after starts with a word that is a size or duration unit, so a number and plain text do not read as a number and its unit (`sent:999 and b`). Swift gives no bidirectional class of a scalar, so right-to-left is read from the code point ranges Unicode gives right-to-left scripts, the default R and AL ranges of the Unicode Character Database's DerivedBidiClass.txt, merged: U+0590–U+08FF, U+FB1D–U+FDFF, U+FE70–U+FEFF, U+10800–U+10FFF and U+1E800–U+1EFFF, combining marks aside. Modifier letters are passed over like punctuation, because some of them (U+02B9, U+02C6 and others) are neutral in that data and take the direction of the letters around them. The rule is generous on purpose: an extra `and` is the same filter.

**The same filter** means `==` on `Filter`: the same subject and the same tree, `and` and `or` flattened and in written order, text values of the same kind (exact, folded or pattern) with the same scalars in the same order, numbers by value, hosts by their bytes, addresses by their bytes and length. So `a and b`, `a b` and `(a) (b)` are the same; `a b` and `b a` are not; `sent:1000` and `sent:1KB` are the same; `actor:Claude` and `actor:claude` are not the same filter, though they match the same records; `actor:"Claude"` and `actor:Claude` are not, and do not match the same records.

**The round trip.** For every filter the parser makes, parsing `text` for the same subject gives the same filter, and printing that gives the same text, scalar by scalar: the written `and` changes neither. A few forms print longer than they can be typed (an IPv6 address with `::` for one zero group, an IPv4-mapped address written in hex, `(a or b)c`, an `and` written beside right-to-left text), so text just within the text limit could print over it. The parser refuses such text (`tooLong`, covering the whole text), so every filter it makes prints within the limits and reads back.

## 6. Limits and cost

`FilterLimits`, each checked before the work it bounds:

| Limit | Value | Checked |
|---|---|---|
| Text | 65,536 UTF-8 bytes | first, before the text is read; then the printed form |
| Terms | 64 | where each term starts, before anything in it is read; a colon standing apart from its key starts none (§3) |
| Depth | 16 levels; each `(` and each `not` is one | at each `(` and `not`, before what follows is read |
| Value | 4,096 UTF-8 bytes after escapes are read (`ObservedString.byteLimit`) | at each scalar of a value |
| Stars | 16 in one value | at each star |

A copied name of 4,096 one-byte controls, the longest to write (`\u{1F}` is six bytes), is under 25,000 bytes, well within the text limit.

**Time.** For text of n scalars (n ≤ 65,536 once the first check passes; text over the limit costs one check of its length and a read of at most 65,537 bytes to find the position): the lexer reads each scalar a bounded number of times (once to find where a token ends, once to read it, and once more at most when it looks past spaces after a key's colon or after a size or duration's number, one word); the parser takes each token once; each value is read in time linear in its length, at most 4,096 bytes, and the address reader stops at 64 bytes; the suggestion for an unknown key compares at most 16 letters with 19 names of at most 8, once, when the error is made; a term whose parts are written apart is copied together and read once more, when its error is made; the printed form, made once to check its length, is linear in the filter. So parsing is linear in the text, a few hundred thousand simple steps at most. No input makes it slower: there is no backtracking and no pattern is built from the text, and none is needed to match a `*` (§11.6).

**Depth.** The recursion is at most 16 levels of four calls (`or`, `and`, `not` or a primary, and the term), refused at the 17th before it is entered. Ten thousand `(` or `not` are refused at the 17th. Choosing the error of a term put together wrongly (§7) reads a term inside reading a term, at most twice: the term after a dash, and that term with its parts together, which has no space outside quotes and no dash before its key, so nothing in it asks for a third.

## 7. Errors

`FilterError` has a `reason` (`FilterError.Reason`, one enum) and a position: `offset` and `length` in scalars, always within the text and covering at least one scalar. `range(in:)` gives the range of the text to mark. The error is the first fault met reading from the left, with one exception below: a term past the limit at its start, before anything in it; a key's relation and quotes before its value; a star in plain text before the text's length. An unclosed `(` is met at the end of the text, though its position is the parenthesis, and so is a printed form over the limit. A reason carries nothing from the text except one hidden, reserved or combining character; the words it is shown with find the text by the position.

**One correction is enough where it can be** (`FilterJoinedTerm`). Four errors say only how a term is put together: `looseComparison`, `equalsForColon`, `unitApart` and `dashForNot`. Their hints ask for the same term, written another way. So before giving one of them, the parser reads the term as the hint would have it: the key, a colon, the relation, the value and its unit with nothing between them, or the term with its dash left out. If the term is then refused, that refusal is the error, with the range its parts have in the text as typed; only a term that would be a filter, any dash before it aside, gets the hint about how it is written. So `tls: >none` is `operatorNotAllowed`, not a loose comparison that is refused again once it is tight; `sent:1.5 B` is `badValue` over the number and the unit; `port = 99999` is `outOfRange`; `-verdict:new` for packets is `keyNotForSubject`.

- **The one exception is a dash before a term that has one of the other three faults** (`-sent:5 KB`, `-port: >5`, `-port=443`). These are two faults in how it is written, and each hint is about one of them, so it takes two corrections in either order. The parts come first: `-sent:5 KB` is `unitApart`, then `-sent:5KB` is `dashForNot`. So a term that gets `dashForNot` has nothing else wrong.
- The term ends with its value. A character written right after it is read with it (`port = 80,443` is `reserved`), and the text after that is not.
- After a space, the end of the text, a parenthesis, a keyword, or a word that starts with a key and its colon is not the term's value: the value is missing (`sent:> or x`, `sent > port:5`).
- A space right after the colon, with no relation after it, is a missing value whatever comes next (`host: x`), as it was. What comes next is not judged: `port: 99999` is `missingValue` and, once the space is gone, `outOfRange`.
- This settles which of the faults in one term is reported. It cannot make two faults into one: `sent > foo` is `badValue` and, once the value is a size, `looseComparison`. A relation or quotes a key does not take, and a value it cannot read, are faults of a part and not of how the parts are put together, and are reported from the left.
- What follows an unknown key is not judged, since the key suggested is a guess; nor is a group after a dash.

**The key suggested for an unknown one** (`unknownKey`) always belongs to the subject. The typed word is compared with the names of the subject's own keys, and with `version` for `tls:` where `tls:` belongs, by edits: a letter added, taken out or changed, or two neighbours swapped. The closest name is suggested when it is within one edit for a word of up to four letters, or two for a longer one, and the first in the order of §3's list when two are as close. When none is that close there is no suggestion, even if a key of the other subject is, so a person who takes the hint never has the key refused again. So `verison:1.3` suggests `tls:` for connections and nothing for packets, and `lenght:5` suggests `length:` for packets and nothing for connections. Nor is there one when a name of a key of the other subject is strictly closer, since the word means that key: `lenth:5` for connections does not suggest `sent:`, two edits away, because `sent:5` would be accepted and mean something else, and `version:1.3` for packets does not suggest `session:`. When the two are equally close, the subject's own key is suggested.

The words below are **proposals**, for the copy guide when M4-05 shows them. They are not in the copy guide. `{key}` is the key as Sight writes it; quoted text in a message is the person's own, cleaned as `displayText` cleans observed text.

| Reason | Position | Proposed words |
|---|---|---|
| `tooLong` | the first scalar past the limit; or the whole text when its written form is over | "This filter is too long." |
| `tooManyTerms` | the 65th term, met where it starts | "A filter can have up to 64 terms." |
| `tooDeep` | the 17th `(` or `not` | "A filter can nest up to 16 levels." |
| `valueTooLong` | the value, to where it passes the limit | "A value can be up to 4,096 bytes." |
| `tooManyStars` | the 17th `*` | "A value can have up to 16 *." |
| `hiddenCharacter(c)` | the character | "There's a character here you can't see. To search for it, write it in quotes as \u{200E}." (with its code) |
| `markWithoutBase(c)` | the mark | "This accent or mark has nothing of its own before it, so it shows on the character before. To search for it, write it in quotes as \u{301}." (with its code) |
| `unclosedQuote` | the opening quote | "This quote is never closed." |
| `unknownEscape` | the backslash and the next character | "Inside quotes, \ starts \", \\ or \u{…}." |
| `badScalarEscape` | the escape, as far as it was read | "\u{…} needs a character code from 0 to 10FFFF, such as \u{200E}." |
| `textAfterQuote` | the first character after the quote | "Put a space after the closing quote." |
| `quoteInsideWord` | the quote | "Put the whole value in quotes." |
| `reserved(c)` | the character | `&`, `|`, `!`: "Use and, or and not." · `=`: "Write = only inside quotes." · `,`: "Use or between values." · `<`, `>`: "Write the comparison after a key, like sent:>1MB." · `\`: "Put this in quotes to search for it." |
| `dashForNot` | the `-` | "Use not, like not host:example.com." |
| `notAKeyName` | the text before the colon, or the colon | "To search for text with a colon, put it in quotes." |
| `unknownKey(suggestion)` | the key | "Sight has no filter key verison. Did you mean tls:?" (typed word cut to 32 characters; the question only with a suggestion) |
| `keyNotForSubject(key)` | the key, also when its colon, a comparison or `=` is written apart from it; or the value of `has:` | "verdict: works on connections, not packets." · "length: works on packets, not connections." |
| `missingValue(key)` | the key, its colon and any relation, with the spaces between them (`host:`, `host: x`, `sent:>`, `sent:> or x`, `sent > `) | "Add a value after host:." |
| `emptyValue` | the quotes | "Quotes need something between them." |
| `looseComparison(key)` | from the key to the end of the comparison, so it ends in `<`, `>` or `=`; for a colon standing apart from its key, the colon alone when that is all that is out of place, else the whole term (§3) | to the comparison: "Write sent:>100KB, with the comparison after the colon and no spaces." · the colon alone: "Write the colon right after sent." · the whole term: "Write sent:1MB, with no spaces." (the marked text itself, with the spaces outside its quotes taken out) |
| `operatorNotAllowed(key)` | the relation; or from the key to the relation's end, when it is written apart from the key's colon or there is no colon in its place (`host > a`, `host: >a`, `host :>a`) | "host: can't be compared with < or >." · `tls:none`: "tls:none can't be compared with < or >." |
| `equalsForColon(key)` | from the key to the `=`, the last of them in `port==443` | "Write host:github.com, with a colon instead of = and no spaces." |
| `quotesNotAllowed(key)` | the quoted text, from its opening quote | "port: takes its value without quotes." |
| `wildcardAlone(key)` | the value | "Use has:host to find connections with any host." |
| `wildcardInPlainText` | the star | "* works after a key, like process:node*. To search for a star, put it in quotes." |
| `badValue(key)` | the value, and a unit written apart from its number (`sent:1.5 B`) | `host`: "host: takes a name, such as github.com or *.github.com." · `address`: "address: takes an address, such as 203.0.113.7 or 203.0.113.0/24." · `port`: "port: takes a number from 0 to 65,535." · `pid`: "pid: takes a process number." · sizes: "Write sizes like 500KB, 1MB or 1.2GB." · `duration`: "Write durations like 500ms, 3s, 2min or 1h." · `tls`: "tls: takes 1.0, 1.1, 1.2, 1.3 or none." · `verdict`: "verdict: takes in-scope, allowed, new, noted, held, stopped, stopped-by-you or seen-only." · `protocol`: "protocol: takes a protocol, such as tcp, udp, dns or tls." · `dir`: "dir: takes out or in." · `has`: "has: takes a key, such as has:host." |
| `outOfRange(key)` | the value, and a unit written apart from its number (`sent:18446745 TB`) | `port`: "port: takes a number from 0 to 65,535." · `pid`: "pid: takes a number from 1 to 2,147,483,647." · others: "This number is too large." |
| `missingUnit` | the value | "Add a unit: ms, s, min, h or d." |
| `unitApart(key)` | from the number to the unit | "Write the unit right after the number, like 1MB." · a size with no decimals, also: "To search for it as a word, write and before it." (never for `duration`, which needs its unit: `duration:5 and s` is refused. Nor for any size with a dot: most are no whole number of bytes, so `sent:1.5 and KB` is refused, though `sent:1.0 and KB` is not) |
| `looksLikeAddress` | the value | "That's an address. Use address:203.0.113.7." |
| `addressWithPort` | the value | "Use port:443 for the port." |
| `bitsPastPrefix(prefix)` | the value | "203.0.113.7/24 has bits past the prefix. Use 203.0.113.0/24." |
| `nothingBefore(word)` | the word | "Something to match has to come before or." |
| `nothingAfter(word)` | the word | "Something to match has to come after or." · `not`: "not needs something after it." |
| `unclosedParenthesis` | the `(` | "This ( is never closed." |
| `unmatchedParenthesis` | the `)` | "This ) has no ( before it." |
| `emptyParentheses` | from `(` to `)` | "Parentheses need something between them." |

## 8. Copy as filter

`Filter.copiedText(_ key: FilterCopyKey, _ value: ObservedString)` writes `actor:`, `process:`, `session:`, `rule:` or `host:` and an observed name as filter text. The value is **always quoted**, `"` and `\` escaped, every hidden character and every combining mark with no raw character of its own before it written as `\u{…}`, every other character as itself. Inside quotes nothing is syntax, so a name can add no syntax, and since every control and direction mark is an escape, it cannot show itself in an order other than its own because of one.

The property, tested over seeded hostile names for every key, and over every Unicode scalar alone and after a letter: the text parses, for connections and (except `rule:`) for packets, to one term whose value is exactly the name, scalar by scalar (`exact` for text keys, `quoted` for `host`), and printing that term gives the copied text again. Put to records, it matches exactly that name, capitals included, and no name one step from it (a scalar more, less or changed, or a letter in its other case); a host, by the host rule when the name is a host name (its ASCII case and one final dot aside).

It refuses, with `FilterCopyRefusal`: an empty name (`empty`); a name Sight had to cut (`cut`), whatever the length of the text it kept, because no filter can say what the rest of it was; a name over the value limit (`tooLong`), which an `ObservedString` cannot be today but a caller could make with a longer limit. A name is never cut to fit.

Copying an address, a port or a whole row is left to M4-05, which can write those values from their types (a TLS version through `FilterTLSVersion(_:)`, which has no value for a version the language does not name).

## 9. Address text

`AddressPrefix(text:)` in `SightNet` is the one strict reader of address text, for the filter and later the scope editor. It reads:

- an IPv4 address as four decimal parts 0 to 255 (`203.0.113.7`); no shorthand (`127.1`, `2130706433`), no hex, and no zero before a part's other digits (`010`), which some readers take as octal;
- an IPv6 address in the forms of RFC 4291 §2.2: eight groups of one to four hex digits in either case, `::` at most once for one or more zero groups, and the last two groups optionally as an IPv4 address (`::ffff:203.0.113.7`);
- then optionally `/` and a prefix length, decimal with no zero before its other digits, at most 32 or 128.

It refuses, with `AddressTextRefusal`: empty text, text over 64 bytes, brackets, a zone (`%en0`), an IPv4 address with a colon and digits after it (a port), a zero before a part's digits, a part over 255 or a group over four digits, a length over the width, and bits set past the length (`203.0.113.7/24`), with the prefix it most likely means (`203.0.113.0/24`). Anything else is `notAnAddress`. The refusal is the first rule its reader finds broken, in this order: the length, brackets anywhere, a zone anywhere, then the address from the left, then the prefix length. So it is not always about the leftmost character: `x[` is `brackets`, `1.2.3.4:443%x` is `zone`. The filter marks the whole value for any of them.

`AddressPrefix.text` writes IPv4 in decimal and IPv6 as RFC 5952 does: lower case, no zero before a group's other digits, the longest run of two or more zero groups as `::` (the first of equal runs), never `::` for one group, and an IPv4-mapped address with its last 32 bits in decimal (§5 of that RFC). The length is written unless it is the whole address. Reading it back gives the same prefix.

`InternetAddress.hasPrefix(_:length:)` is public, for matching an address (§11.2).

On this system, `inet_pton` is laxer than this reader in three ways, each refused here: it reads `010` as ten, it reads a group of more than four hex digits when the value fits (`002001`), and it ignores everything after a `%`. Everywhere else the two agree, which a seeded test checks (§10).

## 10. How it is tested

| Test | What it checks |
|---|---|
| `FilterParserTableTests` | Every key with every relation it takes, values at their edges (port 0 and 65,535, pid 1 and 2³¹−1, sizes 0 to `UInt64.max`, every unit, every TLS version, verdict and protocol word), quoting and escapes, combining marks, wildcards, hosts, addresses, precedence, flattening, `and` written beside right-to-left text and between a number and a unit word, and the examples of the product documents as the ruling writes them; the text each prints as; that quoted is exact and bare folds; that no word is read through canonical equivalence |
| `FilterErrorTests` | Every reason with its offset and length, including offsets past emoji and decomposed letters, and that the first fault met is the one reported; parts of a term written apart, for a key of either subject, with and without a dash before it; every word at most one edit from a key's name, with the key suggested for it or none |
| `FilterHintTests` | The rule of §7 for both subjects, on every term of `FilterAcceptanceTests`' lists, alone and after a dash, and on seeded text (seeds 0 to 39,999 of `FilterAcceptanceTests`, 0 to 9,999 of `FilterRandomInputTests`, and 0 to 19,999 of the first after a dash): each term put together wrongly is corrected as its hint says and no further, by steps that share nothing with the parser's, and has no error left in it, the dash before it counted too. The exception of §7 is counted apart: after the dash is corrected as well, nothing is left. The words that offer `and` before a unit are true where §7 gives them |
| `FilterAcceptanceTests` | Which text is accepted, held for both subjects to a record taken from the parser before M4-12: for each of the 18 keys, every term its lists can write (2,520 to 3,080: spaces between the parts or none, the colon, `=` or nothing, a relation, a value the key reads, bare and in quotes, and others, a unit or a word after it), and one or two terms put together at random (seeds 0 to 39,999). A change to the errors that accepts or refuses one of these texts otherwise fails it. It holds nothing about texts outside the lists, nor what an accepted text means, which the table tests hold |
| `FilterLimitTests` | Each limit at its bound, one under and one over; text far over the limit; 10,000 `(`, `not` and `)`; 30,000 terms; a 65th term with a fault inside it; a colon standing apart from the 64th term's key; a value that never ends; text whose printed form is over the limit |
| `FilterRoundTripTests` | Seeds 0 to 4,999, each for both subjects: a generated filter of every key, nested `and`, `or` and `not`, and text from the hostile alphabet prints as text that parses to the same filter and prints the same again; every value of each closed kind prints and reads back |
| `FilterRandomInputTests` | Seeds 0 to 9,999, each for both subjects: random bytes, random pieces of syntax and hidden characters, and valid filters cut, with pieces inserted or removed, or spliced; every valid filter cut at every scalar; a reserved or hidden character put at every place. Each parses and round-trips, or is refused with a position within the input. Text that parses holds no hidden character raw (other than tab, line feed and carriage return between tokens), no printed filter holds one, and a hidden character put anywhere is refused |
| `FilterCopyTests` | Seeds 0 to 4,999 of hostile names, each hostile piece alone, and every Unicode scalar alone and after a letter, copied and parsed back to exactly that name, with which scalars are written raw, which are escaped and which are refused raw; names of 4,096 bytes; cut names of many-byte characters with every key; canonically equivalent names and names that differ in case copy to different terms; the refusals. Put to records, each copied name matches that name and none of five or six names one step from it, and is not known against a longer name cut to it |
| `FilterEvaluatorTests` | Every key against a fact that fits, one that does not and one that is not known; facts there are none of; every pair of verdict words; `not`, `and` and `or` over the three answers; the deepest filter and 64 terms; a packet's facts, either end, a packet not decoded to its end; a filter put to the wrong kind of record; the count |
| `FilterHasTests` | `has:` for every key of a connection: the thing there, known not to be there, and not known; that `has:tls` and `protocol:tls` answer alike; that the records with no known host are in the count's third part, whichever way a filter asks |
| `FilterTextMatcherTests` | Exact, folded and pattern values, canonically equivalent text, the Kelvin sign, pieces that overlap; every kind of value against a cut name; seeds 0 to 39,999 of short names and patterns over few letters against a slow matcher, whole and cut; every text of up to nine letters `a` and `b` where it overlaps a part of itself; names and values of thousands of bytes made to be slow; the reads of a search, counted: each byte of a name once and never back, on those and on seeds 0 to 4,999 of short ones |
| `FilterConnectionTests` | What a filter reads of a provider's record: a far end the row shows in part or not at all, a name from each source, a direction by each coverage, port 0 over each transport, each protocol over each transport, IPv4-mapped addresses, durations and byte counts for connections open, lost, ended and first seen part-way, times that cannot be, a sum too large to hold; every relation against amounts with one bound, two and none |
| `FilterSoundnessTests` | Seeds 0 to 59,999: a filter over a record known in full answers as a plain reading of it does; with facts then hidden, names cut, amounts bounded and ends left either way round, it gives the same answer or "not known", never the other one |
| `FilterAdapterTests` | The same through the adapter, seeds 0 to 59,999: a true connection, what a provider that is told or one that looks saw of it (the start or the end missed, a wrong direction inferred, bytes counted in part), and what the row shows. Seeds 0 to 29,999: two records of a browser that differ only in where it went give every filter the same count |
| `FilterPacketTests` | What a filter reads of a decoded packet: its far end over each transport, in packets inside packets, in fragments, in an ICMP error, and cut at every byte; its direction from the recording, from the connection and from two that disagree; its length; whom it belongs to |
| `FilterPacketProtocolTests` | Every protocol of 45 packets, whole, carrying data, DHCP or HTTP, cut, split, encrypted and malformed: there, known not to be, or not known |
| `FilterPacketWithheldTests` | A site named in a packet's TLS or HTTP bytes is not found when its connection's row holds the name back, for another account's connection and for a browser's. The same DHCP message to its port and to another gives every question about a protocol the same answer when the port is held back, with the address or alone, and so do two packets of the two families when the address is. Seeds 0 to 29,999: two packets of a browser that differ only in where they went give every filter the same count. Seeds 0 to 9,999: two that differ only in what they carry give every filter the same answer |
| `FilterPacketSoundnessTests` | Seeds 0 to 59,999: a true packet, in others or not, cut, split or encrypted, with or without its direction, joined to a connection that holds some facts back or to none, gives the answer the truth gives or "not known", never the other one |
| `CaptureScopeTests` | The filters that give a scope, with whom it names, what narrows it and the text it prints, which gives the same scope again; a program that shows an agent's identifier as its name; what an identifier may be; one connection of each kind, run as the person, as root by the person, under another person's login, as root by another person, and not known |
| `CaptureScopeRefusalTests` | Every reason with the text it marks, that the first from the left is given, every word of `protocol:`, and the wider scopes that are offered and those that are not; where a filter's terms stand in a text of it |
| `CaptureScopeSoundnessTests` | Seeds 0 to 19,999: a scope takes in only connections its filter picks and that may be recorded, and leaves out none of them but those picked by a shown name alone, a program in a session being the session's whatever user it runs as; an offered scope takes in at least those; each prints as text that gives it again. Seeds 0 to 2,999 of hostile project names: a copied name picks its own session and no other |
| `AddressPrefixTests`, `AddressPrefixRandomTests` | 34 accepted and 71 refused texts; seeds 0 to 19,999 of random and mutated address text, each read back from its printed form, held to no bit set past its length, and compared with `inet_pton` where that reader is not laxer; 20,000 random IPv6 addresses printed and read back |

Suites that loop over seeds or scalars have a time limit; no test bounds wall-clock time.

Each rule was also broken on purpose, one at a time, to see a test fail: each limit off by one (text, terms, depth, value, stars), a hidden character accepted raw, a format character no longer hidden, an unknown escape accepted, a quoted value folded, `not` taking the whole `and` after it, the printer dropping needed parentheses or writing a hidden character raw, the subject check dropped, a cut name copied (also one that kept fewer than 4,096 scalars), and in the address reader a leading zero accepted and bits past the prefix kept. So were the rules for parts written apart, for a dash before them and for the key suggested (M4-12), and, for the record of what is accepted, a space let through after the colon of each key, a size's unit let through apart from its number for each key that takes one, and quotes let through for each key that takes none. So were the rules of §11: the three answers and how they join, what is said of a name that was cut, the search, its table and its reads, each key's fact, each answer of `has:`, what the adapter takes from the row and from the provider's coverage, the bounds of an amount, and the count. And so were the rules of §12: who may be named and how `and`, `or` and `not` join them, each kind of term that is refused, each check of an actor, a session and a connection, the offer, the printed text, and the terms a refusal marks. Every one was caught, some only after a test was added for it.

## 11. Putting a filter to a record

`FilterEvaluator(filter)` makes a filter ready once, and `answer(for:)` puts it to one record after another.

### 11.1 Three answers

The answer is `yes`, `no` or `notKnown` (`FilterAnswer`). **A record matches only when the answer is yes.** A term is not known when it asks about a fact Sight did not learn for that record and what it did learn does not settle the term. `not` leaves "not known" as it is. `and` is no if any part is no, else not known if any part is, else yes; `or` is yes if any part is yes, else not known if any part is, else no. The empty filter says yes to every record.

So `not host:github.com` does not match a connection whose host is not known. Nothing says that it did not go there.

"Not known" is not "none". A connection known to have no session answers no to `session:x` and yes to `not session:x`.

### 11.2 What each key reads

`FilterFacts` is the protocol a record meets, one fact for each key. `FilterConnection` meets it for a connection: it is made from a provider's `ObservedConnection` and coverage, from the destination as the row shows it (`FilterDestination`), and from the words other packages work out and the caller gives (the actor's names, the process's name, the session, the TLS version, the verdict, the rule). `FilterPacket` meets it for a packet (§11.7). Which kind a record is, and the facts only that kind has, are in `FilterRecordKind`.

| Key | Answers |
|---|---|
| `actor` | yes if the shown name or the registry identifier fits |
| `process`, `session`, `rule` | whether the whole name fits, by §4's rules for text |
| `host` | by the host rule for a bare name, and for a quoted one that is a host name; other quoted text exactly. An observed name that is no host name is no bare host. The name is the one the row shows, whoever gave it (below) |
| `address` | the other end's address. Both sides are read with an IPv4-mapped IPv6 address as the IPv4 address it carries, and a prefix on one with its length less 96. So `address:::ffff:203.0.113.0/120` and `address:203.0.113.0/24` match the same records, and `address:::/0` matches no IPv4 address |
| `port` | the other end's port. The record of a connection that is neither TCP nor UDP has 0 where it has no port, so there it is none, and every comparison is no |
| `pid` | the same number |
| `dir` | the same direction. One the provider only infers is not known (`Coverage.inferred`, `../decisions.md` #72 c): the sampling provider cannot tell a connection accepted through another process's listener, or a UDP server, from one that went out |
| `protocol` | see below |
| `tls` | versions in the order of the wire, also one the language has no name for. With no TLS there is no version, so every version comparison is no |
| `verdict` | the row's word; `stopped` also matches `stopped-by-you` |
| `sent`, `received`, `bytes`, `duration` | §11.4 |
| `length` | the packet's length on the wire |
| `has` | whether the thing is there: yes when it is known to be, no when it is known not to be, and not known otherwise. A session, a rule, TLS, an address and a port can be known to be none; `has:tls` asks what `protocol:tls` asks, and `tls:none` finds the connections with none. So can every protocol of a packet read to its end. The rest is yes or not known, since Sight can lack a name but cannot learn that there is none. Yes for a name that was cut |
| plain text | yes if found anywhere in the actor's names, the process's name, the session or the host. Not known if it is found in none of them and one is not known |

**Protocols of a connection.** A connection's record settles its transport, whether it is IPv4 or IPv6 (from the other end's address, an IPv4-mapped one being IPv4), and TLS when that is known. It also rules some out: ARP always, ICMP over TCP or UDP, and mDNS, DHCP and QUIC over anything but UDP. The rest is not known and never no: the record of a connection to port 53 does not say whether it carried DNS.

**Either end.** When a packet's direction is not known, either of its ends may be the far one (`FilterFarEnd.either`). `address:` and `port:` are answered when both ends give the same answer.

**A key the record's kind does not have** (`verdict:` put to a packet) is not known. The parser refuses such a filter for that subject, so this is reached only by putting a filter to the wrong kind of record.

**No filter lists the records it could not check.** `not has:host` matches nothing, ever, because nothing is known to have no name. Those records are the count's third part (§11.5), and the view shows them from there.

**Give it only what the row may show.** A filter answers about whatever it is given, so what the row leaves out could otherwise be found by asking for it, one filter and one count at a time. Two decisions leave something out: another account's connection names no site (`../decisions.md` #62), and Activity never names where a browser went (#98), though its record holds the host, the address and the port while they are recent. So the adapter never reads those three from the record. It takes a `FilterDestination` from the caller: `shown`, with the name, the address and the port the row shows, each perhaps not known; or `notKept`, of which nothing is known to any key, `protocol:ipv4` and `has:` included. A test holds that no filter's count over a browser's record differs with where it went.

**A name only the program gave** is matched like any other. A program can open a connection to one address and name another host in its first bytes. The row shows that name, marked as the program's own, and a filter over a list matches what the row shows. So `host:github.com` finds a connection that only claims that name, and `not host:github.com` leaves it out. A filter is not proof of where a connection went.

### 11.3 Names that were cut

Sight keeps 4,096 bytes of a name and marks a longer one as cut. The whole name is then longer than the part kept, by text nobody has, and an answer is given only when it is the answer whatever that text was.

| Value | Against a cut name |
|---|---|
| quoted | not known, always |
| `host:`, quoted or not | not known, always |
| bare, no star | no when the kept part does not start the value; else not known |
| bare, with stars | no when the text before the first star does not fit the kept part. Yes when the value ends with a star and every piece is found in the kept part, in order. Else not known |
| plain text | yes when found in the kept part; else not known |

A key's quoted value is never judged against a cut name, even one whose kept part already differs, as decision #94 (i) has it.

The system cuts names too, and does not say so: a process's short name holds 15 bytes ([architecture.md](architecture.md) §16). Given that as the whole name, `process:com.example.longname` would say no of that very program. The caller gives the name of the program's file, or marks the short one as cut.

### 11.4 Amounts between bounds

An amount is exact, or known only to lie between bounds (`FilterMeasure`). A comparison is answered when every amount within the bounds gives that answer. With at least 1 MB sent, `sent:>500KB` is yes, `sent:<500KB` is no, and `sent:>2MB` is not known.

- **Byte counts** are exact when Sight saw the connection from its start to its end. Otherwise they are the least it carried. While it is open the count is that of the last report, and more may have moved since. What a hold kept back was not sent: the row of a held upload reads "0 of 1.2 MB" ([views.md](views.md) §13.7), `sent:` compares the 0, and `sent:>1MB` does not find it.
- **A duration** runs from the start to the end, or to the reader's moment (`asOf`) while the connection is open. For a provider that looks at intervals that moment is its latest look (`ConnectionEvent.lookedAt`), never the time now: nobody saw the connection after it. When the start was not seen, it is at least what was seen. When the end was not seen, it is at least until the last sighting, and at most until the connection was found gone, or until the reader's moment while the provider's looks cannot tell whether it is still open.
- Durations are counted in whole milliseconds, to the nearest. Times that contradict each other, such as an end before the first sighting, make the duration not known.
- `bytes` is the sum. One too large to hold is at least the largest number there is.

### 11.5 The match count

`FilterEvaluator.count` counts records by their answer: `matching`, `notMatching` and `notKnown` (`FilterCount`). A caller that reads its records a page at a time adds each answer itself (`FilterCount.add`) and can stop between pages.

The three are never joined: "13 of 2,318 connections today" alone would say that the rest do not match. **Proposed words**, for the copy guide when M4-05 shows them: "13 of 2,318 connections today · 40 could not be checked", the second part only when it is not zero, with the help text "Sight doesn't know enough about these to tell."

The sampling provider knows no host names and no byte counts, and only infers which side opened a connection. With it alone, `host:`, `sent:` and `dir:` leave every connection not checked, and plain text every one it does not match.

### 11.6 Matching without patterns, and what it costs

Text is compared as UTF-8 bytes, which is the same as scalar by scalar: no scalar's bytes start inside another's, and folding the ASCII capitals touches no other scalar. A piece of text is found by the Knuth, Morris and Pratt search, whose table is made once, with the evaluator. The first piece of a pattern must start the name, the last must end it without overlapping the first, and each piece between is found at the first place after the one before. For patterns made only of stars, taking the first place is exact, so nothing is tried twice.

So a term costs a number of steps linear in the length of its value and of the names it reads (one, two for `actor:`, five for plain text), whatever they hold: at most 2 for each byte of a name, once the value's table is made. **One record** costs at most 64 terms × 5 names × 4,096 bytes × 2, or 2.6 million steps; 64 plain words made for it take 2.5 million. A test counts the reads of a search: each byte once, and never back.

**`count` over many records has no bound of its own** and does not stop: 10,412 records made to be slow could take 26 billion steps. So the view reads them a page at a time, adds each answer itself (§11.5), and stops when the filter changes.

The evaluator goes as deep as the filter's tree, at most 35 nodes: 16 levels (§6) of an `or` that holds an `and`, the same outside them, and a term.

Measured on 23 December 2026 with `FilterCostTests`, a release build on an Apple M5 Pro with macOS 27.2.1, processor time, the middle of eleven runs, with other work running on the Mac:

| Filter | Records | Time |
|---|---|---|
| `actor:"Claude Code" sent:>1KB` | 10,412 | 3.6 ms |
| `host:*.example.com` | 10,412 | 2.4 ms |
| plain text, one word | 10,412 | 4.9 ms |
| 64 terms joined by `or`, none matching | 10,412 | 112 ms |
| a name of 4,096 `a`, against a star, 2,047 `a`, a `b` and a star | 1,000 | 6.7 ms |

10,412 is the number of connections in the X4 frame.

### 11.7 What a packet says

`FilterPacket` meets `FilterFacts` for a packet. It is made from the packet's layers (`LayerTree`, [architecture.md](architecture.md) §10.2), the direction its recording states, and the `FilterConnection` it was joined to, if any. The caller joins them; nothing here guesses which connection a packet belongs to. It keeps the facts below and none of the packet's bytes.

| Key | Read from |
|---|---|
| `actor`, `process`, `pid`, `session` | the connection. Without one, not known. The process numbers a capture file gives a packet are not read: they are of processes that could have sent it |
| `host` | the connection, and for a joined packet **never the packet's bytes** (below) |
| `address`, `port` | the packet's own far end (`PacketEnds`) |
| `dir` | which way the packet went: what the recording states, else what the connection's far end gives, when one end of the packet is it and the other is not. Not known when the two disagree |
| `protocol` | the packet's layers |
| `length` | the bytes that were kept and those that were not |

**A packet says no more of where it went than its connection's row does.** Its bytes always hold both addresses, and the first ones often name the site: the server name of a TLS ClientHello, or HTTP's `Host`. The row may hold that back (§11.2). So:

- The host is the connection's. When the row shows none, as for another account's connection (`../decisions.md` #62), it is not known, whatever the bytes name.
- The packet shows an address only when the connection's is known, and a port only when that is. For a browser's connection outside an agent's session (`notKept`, #98) neither is, so neither end of the packet is, this Mac's included, nor the protocols that would tell of it: IPv4, IPv6, ICMP, ICMPv6, mDNS and DHCP. The capture scope never records such a connection (§12.3). This is a second lock, not the first.
- DHCP is known by the port alone: any datagram to port 67 or 68 is read as one of its messages. So whether a packet is DHCP is held back also when the row shows an address and no port.
- HTTP is known by its bytes, on any port, and never by the port (architecture.md §10.2). It tells no port, so it is not held back.
- Nor is a packet whose address or port is held back said to have been read to its end. That nothing else is in it would tell: of two TCP packets of 74 bytes, the one with IPv6 has no data, and the decoder of DHCP comes to the end of a datagram to its port and not of another.
- **Some of the family still shows**, in more ways than these two examples. The length is a fact of its own, and a very short packet has only one family it can be: for example, TCP in an Ethernet frame of fewer than 74 bytes is IPv4. And a packet of which only the start was kept shows how far its headers go: for example, with 40 bytes kept of such a frame, `protocol:tcp` is yes in IPv4 and not known in IPv6. No address, port or name follows from any of it. What a recording can do about the second is in §13, under M4-08.

**A packet joined to no connection** shows its own ends. It could name a host only by a claim in its bytes, one Sight has not tied to an address, and then only the server name of a TLS ClientHello or HTTP's `Host`, never the name a DNS query asks about: the far end there is the resolver. Nothing takes such a name from a packet's layers yet, so its host is not known.

**The contents are not searched.** No key reads what a packet carries, and plain text looks only in the actor's names, the process's name, the session and the host. So a credential in a packet cannot be found by asking for it.

**The ends** are those of the innermost IP packet. One around it only takes it part of the way, and one that an ICMP error quotes is another packet. They are not known when a header says that an IP packet is inside it and that one was not read, or when the header ends before it says what is inside. A tunnel that no decoder reads, or an encrypted one, may hold a packet that nothing here can see; the ends are then those of the packet around it. ARP has neither address nor port here, and ICMP has no port. A later fragment's ports, and those of a protocol with no decoder, are not known.

**A protocol** that was decoded is yes, also when its layer is cut short or malformed. So `protocol:http` says what the packet's row shows, and it is wrong where the decoder is: that looks only for a version at the segment's start, or for the start and the end of a request's first line (architecture.md §10.2), so it says yes to text that only looks like HTTP, such as a line of prose that ends in `HTTP/1.1`. A protocol is known not to be there only for a reason:

- The packet was read to its end, and neither its address nor its port is held back: decoding came to TCP, UDP or ICMP, every layer was decoded, each message of a segment among them, and no byte is missing. Then nothing else is there. A TCP segment with no data is known to carry no TLS, also when its connection uses TLS.
- Decoding came to the transport. Then the protocols up to it are settled, and mDNS, DHCP and QUIC run over UDP only.
- An IP packet is no ARP frame, and nothing runs over ARP.

Any other is not known. So `protocol:http` is yes or not known for a TCP segment with data, and never no: a segment in the middle of a message has nothing that says what it is. And until there are decoders for them, `protocol:dns` and `protocol:tls` are not known for any packet with data that was not read to its end.

**What it costs**, measured as in §11.6: 1.7 µs to read a decoded packet's facts, and 0.2 µs to answer `port:443 protocol:tcp` for it. Decoding it first is measured in [architecture.md](architecture.md) §10.2.

## 12. The capture scope

"Record these connections" (B5, X4) and "Record this connection" (B10) start a recording. A `CaptureScope` says what that recording may take in. It is **narrower than a filter on purpose**: a filter picks among rows that are already there, and a scope decides what is written about software from now on. What a scope cannot hold is refused with its reason. Nothing is ever left out silently, because leaving out a condition would record more.

### 12.1 What a scope is

| Part | What it holds |
|---|---|
| `subjects` | whose connections: actors by registry identifier, sessions by `SessionID`, or one connection by `ConnectionID`. Never empty |
| `narrowing` | a filter over what a connection's record has when it starts: `host:`, `address:`, `port:`, `dir:`, and `protocol:` with `tcp`, `udp`, `ipv4` or `ipv6`. Empty for all of them |

A connection is in the scope only when a subject is known to name it and the narrowing filter answers yes (§11.1), and never when it is known to be another person's. An answer of "not known" leaves it out: while a connection's host is not known, `host:a.example` leaves it out, and so does `not host:a.example`. The same goes for `dir:` and a direction the provider only infers (§11.2).

A host is the name the row shows, whoever gave it (§11.2). So `actor:claude-code not host:github.com` also records a connection to GitHub whose program names another host.

**Another person's** follows from the one definition the product has for that, which belongs in `SightCore`. The login wins over the user a program runs as:

- Root and the system's own accounts are nobody's login. A program that runs as root is asked who started it, where that can be known.
- Another person's `sudo` of an agent is another person's, and is refused. The person's own `sudo` is the person's.
- A program inside a session is as that session is, whatever user it runs as. So what the person's agent starts with `sudo` is in the agent's scope and is recorded.

The caller gives the fact with each session and connection (`isAnotherPersons`), and the scope does not work it out. A program **known** to be another person's is never in a recording. Where that is not known, it counts as the person's own.

**An actor is its registry identifier alone**, resolved from a verified signature. The connections list matches `actor:` against the name a row shows too (§11.2), and a program chooses that name. A scope does not: a program that calls itself `claude-code` is in the list that `actor:claude-code` picks, and never in the scope it gives. An actor or a session that Sight recognizes only by where a file is, the registry's weaker rule ([actors-and-agents.md](actors-and-agents.md) §3), is refused.

**A session is one that is running now**, held by its identifier. Its project's name only picks it. A session of the same project that starts later is not in the scope.

**`CaptureScope.text`** writes the scope as a filter, each actor as its identifier: `actor:"claude-code" dir:out` prints `actor:claude-code dir:out`. With the same actors and sessions to name, that text gives the same scope again. It is never longer than the filter it came from. A scope for one connection has none, since no filter names a connection.

### 12.2 From a filter to a scope

`CaptureScope(filter, among: candidates)` takes the filter's top-level parts, which must all match, and sorts each:

- **who**: a tree of `actor:` and `session:` joined by `and` and `or`. `actor:claude-code session:acme-api` is that agent's sessions of that project.
- **where**: a tree of the narrowing keys, `not` included.

`CaptureCandidates` is what the caller knows at that moment: the registry's actors, and the running sessions of every person. A session known to be another person's is refused by name; leaving it out would hide that the filter picks it.

`CaptureScope(connection)` makes the scope of one connection. It asks whether it is another person's and whether an agent or a bot made it, not how Sight recognized that agent: the person picked this connection itself, and nothing else can come in under its name.

### 12.3 What is refused

The first reason met from the left is given (`CaptureScopeRefusal`), with the terms it is about. Three are asked only once every term has been read: whether anybody is named, whether anybody is all that is asked for, and whether the sessions that are left may be recorded. `Filter.range(ofTerms:in:)` finds them in the text the person typed or in the printed one.

- **No who.** A destination for everyone would record browsers, and other people's programs. For the same reason a scope is never "everyone except", and never "this agent, or that host". INS-2 names a destination among the things a recording can be for, so this is part of the owner's question (§13).
- **Browsers**, always. A scope never says where a person browses. A browser that an agent runs in its own session is that agent's activity (`../decisions.md` #98).
- **Apps**, and any program that is no agent's or bot's, until the owner decides whether a recording may be for an app a person uses (backlog, M4-08; hard rule 11).
- **Another person's** session or connection, when it is known to be one (§12.1). The reason is named `anotherAccount`.
- **What made it is not known**: a connection or an actor not known to be an agent's or a bot's.
- **What is known only later**: `sent:`, `received:`, `bytes:`, `duration:`, `tls:`, `has:` and the other words of `protocol:`; and `verdict:` and `rule:`, which can change after the start. Recording first and filtering afterwards would write packets outside the scope.
- **What does not hold still**: `process:`, a name its program chose; `pid:`, a number that passes to another program; plain text; a `*` in an actor or a session.

### 12.4 The wider scope that is offered

When the first reason is a term known only later, the refusal may carry an `offer`: the scope the filter gives with every top-level part that holds such a term left out. `actor:claude-code sent:>100KB` offers `actor:claude-code`. It records more than the filter picks, so it is only for the person to choose, shown by its own text. There is no offer when what is left names nobody or is refused itself, and none for any other reason.

X4's own example, written `actor:"Claude Code" sent:>100KB` in this grammar, is refused first for its actor: "Claude Code" is a name and not an identifier. The refusal suggests `actor:claude-code`, and with that the size is refused, with the offer above.

### 12.5 Proposed words

**Proposals**, for the copy guide when M4-05 shows them. "Scope" already means what an agent may reach, so no sentence here uses it. Each says why, as something about recording or about what Sight does and never as a mistake of the person's: every one of these filters is a good filter for the list. Where there is something to write instead, the sentence says it.

| Reason | Marked | Proposed words |
|---|---|---|
| `notConnections` | the whole filter | "This filter picks packets. A recording starts from connections." |
| `nobodyNamed` | the whole filter | "Sight records agents and bots, not the apps you use. Add who to record, like actor:claude-code." |
| `everyoneExcept` | the actor or session after `not` | "Sight records only who is named, so not doesn't work here. Name who to record, like actor:claude-code." |
| `whoOrWhere` | all the terms of the `or` | "One recording can't mix who and where with or. Record each agent on its own, like actor:claude-code host:github.com." |
| `knownLater(key)` | the term | "sent: is known only after a connection starts, so it can't choose what to record." · `verdict` and `rule`: "verdict: can change after a connection starts, so it can't choose what to record." · `has`: "has: asks what Sight has learned, so it can't choose what to record." · `protocol`: "Only tcp, udp, ipv4 and ipv6 can choose what to record." · with an offer, a button: "Record actor:claude-code instead", and beside it: "This records more than the filter shows." |
| `plainText` | the text | "Plain words can match anything, so they can't choose what to record. Use a key, like actor:claude-code." |
| `programsOwnName` | the term | "A program picks its own name, so process: can't choose what to record." |
| `reusedNumber` | the term | "macOS gives a program's number to another one later, so pid: can't choose what to record." |
| `wildcard(key)` | the term | `actor`: "With *, a recording could take in more than you expect. Name each agent in full, like actor:claude-code." · `session`: "With *, a recording could take in more than you expect. Write the project's name in full." |
| `unknownActor(suggestion)` | the term | "Sight knows no agent by that identifier. Did you mean actor:claude-code?" (the question only with a suggestion) |
| `unknownSession` | the term | "Sight sees no session of that project running. A recording starts from a running session." |
| `notVerified` | the term, or every term about who for a session | "Sight knows this agent only by where its file is, and another program could be put there. So Sight can't record it by name." |
| `browser` | the term | "Sight doesn't record browsers you use, because that would show where you browse." |
| `notAnAgent` | the term | "Sight records agents and bots, not the apps you use." |
| `anotherAccount` | every term about who | "This runs under another person's login on this Mac, so Sight doesn't record it." |
| `notKnown` | the term, or every term about who for a session | "Sight can't tell whether this is an agent, so it doesn't record it." |
| `nobodyInCommon` | from the first term about who to the last | "No agent or session matches all of this at once. To record either, use or." |

`nobodyNamed`, `notAnAgent` and `browser` say what Sight does today. What else a recording may be for is the owner's to decide (§13), and these three change with that.

An actor is suggested only when one entry alone has the name that was written, whatever its capitals, and only when it can be recorded, so the hint does not lead to a second refusal of the actor.

### 12.6 What a capture expression would need

A scope is a value. Nothing of it is put into a command, a capture expression, a path or a pattern by joining text (hard rule 4), and this piece translates it into none. If the capture engine (M4-08) wants the kernel to drop packets early, that is work of its own, and needs:

- instructions built from the values: an address as its bytes and length, a port as a number, a protocol as one of four cases. Never from `CaptureScope.text`;
- a rule for what the kernel cannot know. Who made a packet, under whose login, and a host's name are not in it. So an expression can only be a first sieve, and must let through at least everything in the scope: a part with `host:`, under `not` too, counts as passed;
- the whole scope asked behind the sieve, before a packet is written, with "not known" leaving it out.

## 13. Left for the next pieces

- **M4-02, each new decoder.** A new kind of layer gets its line in `PacketProtocols`, where the compiler asks for it. The TLS and HTTP decoders may give `FilterPacket` a host for a packet joined to **no** connection, from the ClientHello's server name or the `Host` header alone, as a name the packet claims (§11.7). For a joined packet the host stays the connection's: `FilterPacketWithheldTests` holds that with the name in the bytes.
  - **A rule for whoever builds one.** A protocol whose decoder is chosen by the port tells the port. It is held back when the port is, and so is whether the packet was read to its end. DHCP is the first (`PacketProtocols.tellingPort`). A DNS decoder that goes by port 53 puts DNS on that list and on the one held back with the address, and brings a test that a browser's packet to that port answers as one to any other does.
- **M4-05, the packet list.** It makes each `FilterPacket` with the connection the packet belongs to, as that one's row shows it, and gives none only when there is no record of one, never because the row holds something back. The Source and Destination columns take their ends from `PacketEnds`, as the filter does, so they are empty where it holds them back, and they never show an end the filter does not read. Two cases need care, here and wherever else a packet is joined to a connection:
  - **A packet inside a tunnel is never joined to the tunnel's own connection.** It is joined by its innermost ends, those `PacketEnds` gives for no connection. The tunnel's row shows where the tunnel goes and holds back nothing of what is inside, which may be a browser's packet.
  - **A packet that cannot be placed is not one with no record.** A later fragment has no ports, so nothing says which connection it belongs to, and that one's row may hold its address back. Such a packet is left out or held back, and never given as one joined to none.
- **M4-05.** The caller of `FilterConnection`: it gives the words other packages work out, and only what the row may show: `notKept` for a browser's destination outside an agent's session, and no name for another account's (§11.2). It gives the provider's coverage, the name of a program's file and not the system's short name (§11.3), and the latest look as `asOf` (§11.4). The count's words, and a way to show the records this filter could not check, from the count's third part (§11.5). The count is made a page at a time (§11.6). Completion from `FilterKey` (its subjects and relations), the bar's marks from `FilterError.range(in:)`, the chips as filters (`verdict:new`; `verdict:held or verdict:stopped`), and "Copy as filter" for addresses, ports and rows. **Done when** the bar draws each term in its own left-to-right isolate, by text attributes and never by characters put into the string, checked on `actor:"\u{5D0}" "\u{5D1}"` and `not \u{5D0} \u{5D1}` (§14). For Record: the candidates of §12.2 from the registry, the session engine and the list of browsers; the refusals, their marks and the offer; completion that writes an actor's identifier, not its name; and a line that says programs Sight knows to run under another person's login are not recorded.
- **M4-08, the capture engine.** It asks the scope about each connection (§12.1): whether it is another person's, by the one definition the product has for that; the signature rule that recognized the actor, from the attribution and never from a name; the sessions' processes as they start, whatever user they run as; and `narrowing` through `FilterEvaluator`, where only yes is recorded. It never makes a scope from anything but the two initializers. And:
  - **It asks again whenever a connection's record changes**, its host above all, and stops recording the connection at the first answer that is not yes. A host can be learned late, and it can change, so `not host:a.example` may be yes at first and no later.
  - **The rule of who is in a scope becomes a function** beside `CaptureScope`, in that ticket's first pull request. Today only §12.1 states it, and `CaptureScopeSoundnessTests` holds a copy of its own, which then moves onto the function.
  - **It keeps the whole of a packet's headers and the start of its data**, or all of the packet, and never cuts one within its headers. Where a packet was cut can tell its family when its address is held back (§11.7), and most filters cannot answer about what was not kept.
  - **The owner's question** is what a recording may be for besides agents, bots, their sessions and their connections: an app the person uses, a browser, and a destination with nobody named, which INS-2 promises. The scope refuses all three until it is answered (§12.3).
- **Perhaps later: a key for how a name is known**, so that a filter can ask for names tied to the address and leave out those only the program gave (§11.2). Nothing is built for it.

## 14. Verify

- **Right-to-left text.** Bidi controls are escapes, but strong right-to-left letters (Hebrew, Arabic) are not hidden and stay raw. Between two right-to-left runs, the characters around them (quotes, spaces) take the runs' direction, so `actor:"\u{5D0}" "\u{5D1}"` (written here with escapes, so this page does not reorder; in the bar they are the Hebrew letters alef and bet themselves) could be shown with its values swapped, and `not \u{5D0} \u{5D1}` with its two terms swapped. The printer writes `and` there (§5), so the canonical text and a copied filter hold their order. What a person types is shown as typed: M4-05 draws each term in its own left-to-right isolate, by attributes and never by characters put into the string, as a Done-when (§13), and checks it on these two examples.
- **Copied text must reach the bar scalar for scalar.** `é` as one scalar and `e` with U+0301 are equal as Swift strings, so any step that normalizes text (the pasteboard, a text field, a conversion through `NSString`) would silently change what an exact value matches. M4-05 checks that a copied filter of each form, put on the pasteboard and pasted into the bar, parses to the same value.
- **Look-alikes of the syntax.** Characters that look like syntax but are not (`＂a＂` with full-width quotes, `actor∶x` with a ratio sign, `a ｏｒ b` with full-width letters) parse as plain words, as they should. The bar's highlighting must show them as plain text, never as a key, a quote or a keyword.
- **Unicode tables.** Which scalars are hidden or combining comes from the running system. A scalar unassigned on one macOS and assigned on a newer one is escaped by the older and raw from the newer; printed text always parses where it was printed. A filter saved on a newer system and read on an older one could hold a raw scalar the older refuses. Nothing saves filter text yet; when something does, it is checked.
- **The actor identifier.** `actor:` matches the shown name or the registry identifier (`actor:claude-code`). It is checked on real identifiers once agents.json has entries from the probe tool. A program can show any name, so a program that calls itself `claude-code` fits `actor:claude-code` too.
- **Bar ergonomics.** Whether people write the comparison after the colon without help, and whether the proposed words for `looseComparison` are enough, is checked with M4-05's completion. A colon standing apart from its key gets `looseComparison` too, at the colon (`sent :1MB`) or over the whole term (`actor : x`), and M4-05 shows the words §7 has for each: it tells the three apart by the marked text, which ends in a comparison's sign, is one colon, or is neither.
- **A host in a scope.** A connection's host may be learned only from its first packets (the TLS ClientHello), and then a scope with `host:` leaves those packets out, or the whole connection. M4-08 measures how often that is and says so where it is shown.

## 15. Where this differs from the plan

Recorded for the review; the lead's rulings win where they and the plan differ.

- Letter case follows the ruling: a quoted value is exact, an unquoted value folds ASCII capitals only, a host is compared by the host rule either way, and "Copy as filter" always quotes, hosts included.
- Positions are Unicode scalars, as the ticket's brief asks, not UTF-8 bytes. The error is one struct whose reasons are one enum, so no error can lack a position. The error is the first fault met reading from the left, except for a term put together wrongly (§7).
- The hidden set adds Cf, Cn, Cs, Zl, Zp, `Bidi_Control` and four characters that draw nothing to the plan's controls, white space, default-ignorables and U+2800; a combining mark with no base of its own value is an escape too.
- Only text keys take quotes. The plan's `verdict:"in scope"` is not read: each word has one spelling, and the chips are filters built from words, not from text.
- A star alone is refused for every key (`wildcardAlone`), not only `host:`; a star in plain text is refused (`wildcardInPlainText`).
- A dash before a key, a group or quotes is refused with a hint to use `not` (`dashForNot`); a plain word may still start with `-`.
- `sent:>` with no value after it, spaces or none, is `missingValue`; `sent:> 1MB`, `sent: >1MB`, `sent :>1MB` and `sent > 1MB` are `looseComparison`; `host=x` is `equalsForColon`; `actor > x`, `actor: >x` and `actor :>x` are `operatorNotAllowed`; `sent:>1 MB` is `unitApart`. Each is given only when the term has no fault left once it is written that way, a dash before it aside (§7).
- Sizes take `B` as a unit as well as none. Of equally short printed forms, one with no decimals comes first (`100KB`, not `0.1MB`), then the larger unit; zero duration prints `0s`.
- The printer writes `and` beside right-to-left text and between a number and a unit word.
- The plan said printing never makes text longer. It can (§5), so the text limit also applies to the printed form.
- "Copy as filter" refuses a name Sight had to cut, as the brief asks, where the plan copied its kept text.
- A `tls:` version is a `FilterTLSVersion`, not a wire value, so every value prints.
- IPv4-mapped addresses print with a decimal tail, as RFC 5952 §5 recommends.
- `FilterFacts` is a protocol and not one struct for both kinds of record, so the packet side can meet it without a change here. A key the record's kind does not have is not known.
- A protocol the record of a connection does not settle is not known (§11.2). The plan read a connection's protocols as complete, which would have said that a connection to port 53 carries no DNS.
- An amount has bounds (`FilterMeasure`), where the plan had one flag for lower bounds. The end of a connection can be uncertain as well as its start.
- `has:` has three answers: whether the thing is there, or not known. The plan had two, whether the fact is known, so that `not has:host` would list the records that could not be checked. That is the count's third part now (§11.5), and `not has:session` finds only connections known to be in no session.
- The adapter takes the destination from the caller, in the row's form, and never from the record (§11.2). The plan read the record's.
- The bytes of an open connection are "at least" (§11.4), where the plan took them as exact.
- A name that was cut is judged by §11.3, where the plan compared the kept part as if it were the name.
- The count has no variant that checks for cancellation. The caller counts a page at a time.
- A capture scope names an actor by its registry identifier alone, and a session by its own identifier, where the plan kept the filter's text for both. `process:` and `pid:` say nothing of who in a scope, where the plan took them.
- A scope takes agents and bots only. The plan left open what else it may take, and so does this until the owner rules.
- Who may be a tree of `and` and `or`, where the plan took one term or one `or`, so `actor:claude-code session:acme-api` works.
- `protocol:icmp` and `protocol:icmpv6` are refused in a scope: a connection's record does not settle them, so such a scope would record nothing and not say why.
