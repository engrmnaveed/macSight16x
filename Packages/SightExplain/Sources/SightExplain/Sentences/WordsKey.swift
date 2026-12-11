// SPDX-License-Identifier: Apache-2.0

import Foundation

/// A key of the words sentences are built from: its English text with `%@` where a name or a number goes, and a
/// comment for the translator. `SentenceKey` holds the templates' words, `PhraseKey` the words that stand where a name
/// would.
///
/// There is no String Catalog yet (ruling L6 on M2-10). A key is looked up where `GlanceStatusText`'s strings are: in
/// the bundle `String(localized:)` uses for this package by default (`lookupBundle`), in the default table, keyed by
/// its English text, which is also what is shown when no table holds it (`text(_:_:)` says why it does not call
/// `String(localized:)` itself). Each template's words are one key, chosen in one function, so a translator sees whole
/// sentences. An argument goes in as it is and is never read as a format: a name holding "%@" shows "%@". Numbers
/// come only as text from `SightFormatter`, never as a number the lookup would format by itself. M1-22 makes the
/// catalogs for this package and `SightUI` together, and replaces `Plural` with the catalog's plural variations.
///
/// Words marked as proposals are not in the copy guide yet.
protocol WordsKey: CaseIterable, Sendable {
    /// The key with its arguments in place, to be looked up. A key with fewer than four arguments ignores the rest.
    func resource(_ first: String, _ second: String, _ third: String, _ fourth: String) -> LocalizedStringResource
}

extension WordsKey {
    /// The bundle `String(localized:)` uses by default anywhere in this package, `GlanceStatusText` included: the
    /// main bundle, since the package has no resources. When M1-22 gives the package a catalog, this becomes the
    /// package's own bundle, for both.
    static var lookupBundle: Bundle {
        .main
    }

    /// The key looked up, with its arguments in place.
    ///
    /// The words are looked up by their key in `lookupBundle`, in the table the key's resource names (the default
    /// one), and the arguments put in by `String(format:)` with no locale. `String(localized:)` is not used for this
    /// last step: on macOS 27.2 it wraps every argument in an isolate pair of its own whenever any argument holds
    /// right-to-left text, which would double a name's pair and isolate an ASCII name beside it, so a sentence's text
    /// would depend on its neighbour. The arguments are only ever text, so the format reads none of them. An
    /// independent review reproduced this on macOS 27.2, and the lead accepted the departure from ruling L6 (S8).
    ///
    /// M1-22 must keep:
    /// - the lookup plus `String(format:)` with no locale; never `String(localized:)` or `Text(LocalizedStringKey)`
    ///   with a name in it, and the UI uses `Text(verbatim:)`;
    /// - only `%@` / `%n$@` arguments, all four always passed;
    /// - a test that each translation's specifiers match its key, since a bare `%` or a `%d` reads a String as
    ///   something else;
    /// - plurals chosen by an integer while the number shown stays the formatter's (verify catalog plural selection
    ///   with no locale);
    /// - the right-to-left hostile test rerun with the catalog loaded.
    func text(_ first: String = "", _ second: String = "", _ third: String = "", _ fourth: String = "") -> String {
        let resource = resource(first, second, third, fourth)
        let words = Self.lookupBundle.localizedString(forKey: resource.key, value: resource.key, table: resource.table)
        return String(format: words, first, second, third, fourth)
    }
}
