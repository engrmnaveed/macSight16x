// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture

/// Checks what must hold for the DHCP layer of any bytes: the number of its values, and that every text in it is hidden
/// from where a credential may start, and from nowhere else. Where that is, `SecretTextCheck` works out a second time.
enum DHCPLayerCheck {
    /// The names whose bytes are always hidden.
    private static let hidden: Set<LayerFieldName> = [
        .dhcp(.hiddenText), .dhcp(.authentication), .undecoded,
    ]

    /// The problems of a layer, none when it is right.
    static func problems(of layer: Layer, in tree: LayerTree) -> [String] {
        let options = layer.everyPart(.dhcp(.option))
        let values = options.flatMap(\.parts).count { part in
            switch part.value {
            case .address: true
            case .number: part.name != .dhcp(.optionCode) && part.name != .dhcp(.clientIdentifierType)
            default: false
            }
        }
        var problems = values > LayerLimits.optionValues ? ["\(values) values"] : []
        // Options that are not read are the rest of a list of them, beside those that are.
        let lists = layer.fields.filter { $0.value == .group }.map(\.parts)
        let unread = lists.joined().filter { $0.name == .dhcp(.optionsNotRead) }
        for field in layer.everyLeaf.filter({ hidden.contains($0.name) }) + unread where field.value != .hidden {
            // The 44 bytes before the names hold no text.
            if field.name != .undecoded || field.range.lowerBound >= layer.range.lowerBound + 44 {
                problems.append("\(field.name) at \(field.range) is not hidden")
            }
        }
        // The two names are texts of their own, though one that fills its field has the other right after it.
        let start = layer.range.lowerBound
        let names = [start + 44 ..< start + 108, start + 108 ..< start + 236].map { place in
            layer.fields.filter { place.contains($0.range) }
        }
        for fields in names + options.map(\.parts) {
            problems += texts(in: fields, tree)
        }
        return problems
    }

    /// The problems of the texts among fields that follow one another. A text is one field, or two when the rest of it
    /// is hidden, or the hidden one alone.
    private static func texts(in fields: [LayerField], _ tree: LayerTree) -> [String] {
        fields.indices.flatMap { index -> [String] in
            let field = fields[index]
            var text = [field]
            if isText(field) {
                text += fields[(index + 1)...].prefix(1).filter { $0.name == .dhcp(.hiddenText) }
            } else if field.name != .dhcp(.hiddenText) || index > 0 && isText(fields[index - 1]) {
                return []
            }
            let range = field.range.lowerBound ..< (text.last ?? field).range.upperBound
            let secret = SecretTextCheck.secret(in: [tree.untrusted(range)], startsWithUserName: true)
            return SecretTextCheck.problems(
                of: text,
                shown: field.name,
                secret: secret.map { ($0.start, .dhcp(.hiddenText)) }
            )
        }
    }

    private static func isText(_ field: LayerField) -> Bool {
        if case .text = field.value {
            true
        } else {
            false
        }
    }
}
