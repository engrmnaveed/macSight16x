// SPDX-License-Identifier: Apache-2.0

/// Makes text read from another process safe to print.
///
/// A path or an identifier is set by whoever made the program, so it may hold an escape sequence that
/// rewrites a terminal, a line break that forges a line, or a direction override that makes a name read
/// as another. Nothing listed in `needsEscape` reaches the output raw.
enum Escaping {
    /// Whether a character must not be printed as it is: control characters, line and paragraph
    /// separators, format and invisible characters (zero-width characters, direction controls, tag
    /// characters), private-use and unassigned code points, the blank Braille pattern, and every kind of
    /// white space except an ordinary space.
    static func needsEscape(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        switch properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned:
            return true
        default:
            break
        }
        if properties.isDefaultIgnorableCodePoint || properties.isBidiControl {
            return true
        }
        if properties.isWhitespace {
            return scalar != " "
        }
        return scalar.value == 0x2800
    }

    /// Plain-text form: a backslash is written `\\`, and each character that needs it `\u{1B}`, in hex.
    /// The backslash is escaped so that an escape in the output cannot be confused with one in the text.
    static func plain(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            if scalar == "\\" {
                result += "\\\\"
            } else if needsEscape(scalar) {
                result += "\\u{" + String(scalar.value, radix: 16, uppercase: true) + "}"
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    /// JSON form, with its quotes: `"` and `\` as JSON writes them, and each character that needs it as
    /// `\uXXXX`, in pairs above the Basic Multilingual Plane. It reads back as the original text.
    static func json(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            if scalar == "\"" {
                result += "\\\""
            } else if scalar == "\\" {
                result += "\\\\"
            } else if needsEscape(scalar) {
                for unit in String(scalar).utf16 {
                    let digits = String(unit, radix: 16, uppercase: true)
                    result += "\\u" + String(repeating: "0", count: 4 - digits.count) + digits
                }
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }
}
