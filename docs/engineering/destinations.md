# Destinations: naming where a connection goes

How 16x Sight turns a host name into a service and a category ("GitHub, code hosting"). Ticket M2-09. This document starts with the one part that exists today, the bundled public suffix list, and grows as the ticket's pull requests land.

**Status:** the list is in the repository and nothing reads it yet. The reader for it, the knowledge base of services (`destinations.json`) and the lookup arrive with the next pull requests of M2-09. Until then the app does not use the file and does not ship it.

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

### 1.4 How Sight will treat it

These are the rules the reader is built to (M2-09). They are stated here so the file and the code can be reviewed against the same text.

- **It is untrusted input**, like every data file: read by a plain byte loop with stated limits, and refused whole if anything is off. Planned limits: 1 MiB, 65,536 lines, 1,024 bytes a line and 32,768 rules. The copy above is well inside each.
- **Nothing fetches it at run time.** The app makes no network call for it (hard rule 6). A newer list reaches people with a newer release.
- **A refused list does not stop the app.** Services are still named from the knowledge base; only the registrable domain of an unrecognized host is then unknown, and is shown as unknown, never as none.

### 1.5 Updating the file

Done by a pull request, before a release:

1. Fetch the file from the one source above. Do not take it from a mirror, a package or another project.
2. Replace `Resources/Registry/public_suffix_list.dat` with it. Do not edit it.
3. Update the table in §1.2 and the entry in `NOTICE`: version, commit, SHA-256, size and counts.
4. In the pull request, give the old and the new SHA-256.
5. The reviewer fetches the file again from the same source and compares its SHA-256 with the one in the pull request. The publisher updates the list often, so the reviewer may get a newer one: then the version and commit lines in the two files say which is which, and the author fetches again.
