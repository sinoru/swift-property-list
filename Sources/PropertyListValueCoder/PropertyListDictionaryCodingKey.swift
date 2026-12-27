//
//  PropertyListDictionaryCodingKey.swift
//  PropertyListValueCoder
//

/// The key a dictionary's value is read under, where the decoder reads the dictionary itself.
///
/// It stands where the standard library's own key for a dictionary would have: the same string,
/// and the same integer for a string that spells one, so a value that looks at the path it is
/// decoded at, and an error that reports one, see what they did. The integer is worked out when it
/// is asked for rather than when the key is made. The standard library's key parses every string
/// it is made from, and nearly no key is ever asked for its integer.
struct PropertyListDictionaryCodingKey: CodingKey {
    /// The key, as the dictionary spells it.
    let stringValue: String

    /// The integer the key spells, or `nil` for one that spells none.
    ///
    /// - Complexity: O(*n*), where *n* is the length of the key.
    var intValue: Int? {
        Int(stringValue)
    }

    /// Creates the key a dictionary spells as `stringValue`.
    init(stringValue: String) {
        self.stringValue = stringValue
    }

    /// Creates the key that spells `intValue` in decimal.
    init(intValue: Int) {
        self.stringValue = "\(intValue)"
    }
}
