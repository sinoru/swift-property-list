//
//  PropertyListValueDecoder+DirectlyDecodable.swift
//  PropertyListValueCoder
//

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PropertyListValue

/// A standard library type the decoder reads itself, to the result the type's own `init(from:)`
/// would have come to through a container.
///
/// An `Array`, a `Dictionary` and an `Optional` each decode by asking the decoder for a container
/// and the container for one value at a time. None of those initializers can be inlined into a
/// caller or specialized for what the collection holds, so every element is read through the
/// container's witness table as an unknown `Decodable`, and a dictionary's initializer besides
/// parses each key for an integer, casts it back to the key type and grows as it goes. Reading a
/// stored `[String: Date]` of a hundred that way took four times what a cast of the same object
/// does, and four fifths of it was that loop rather than anything the property list asked for.
///
/// What a conforming type reads here is what its `init(from:)` reads through this decoder's
/// containers, element by element: the same values, and for a tree that cannot be read the same
/// error at the same coding path. A tree a conforming type is not stored as — an array asked for
/// where a string is — is handed to the type's own initializer, which refuses it as it always
/// has. The tests hold the two readings against each other.
protocol PropertyListDirectlyDecodable {
    /// Reads `value` as this type.
    ///
    /// `value` is `decoder`'s own when `key` is `nil`, is found inside `decoder` under `key`
    /// otherwise, and with no `decoder` either is the whole tree.
    ///
    /// A static method where the standard library would have an initializer, as `Decodable` has
    /// `init(from:)`. This is called for a type known only when the program runs, so what runs
    /// is the one implementation for every `Array` or every `Optional`, and that is handed the
    /// type of the elements and not the type it is making. A method does not need it: what it
    /// reads goes where the caller made room for it. An initializer has `self` to hold while it
    /// is being made, has to know how large that is, and asks the runtime for the type on every
    /// call, delegating to another initializer or not. Decoding the tree of an array of a
    /// hundred numbers took a tenth longer for it, and one of a hundred optional strings, which
    /// calls this for each of them, 170K instructions against 99K.
    static func decode(
        _ value: PropertyListValue,
        in decoder: PropertyListValueDecoder._Decoder?,
        forKey key: (any CodingKey)?
    ) throws -> Self
}

extension PropertyListValue {
    /// Whether this is an array or a dictionary.
    var isCollection: Bool {
        switch self {
        case .array, .dictionary:
            true
        default:
            false
        }
    }
}

// MARK: - Single values

// A collection of one of the six kinds of single value a property list stores, each element
// stored as that kind, is the plainest thing a property list holds and the one most often asked
// for. It is read in a loop that only looks at each element's case: no key is made for an
// element, and no error prepared for one. An element stored as anything else ends the loop
// without an answer, and the collection is read again the general way, which is where a number
// of another kind is converted, a `nil` refused, and a mismatch reported. Only a collection that
// was going to fail or be converted is read twice.
extension PropertyListValueDecoder {
    /// Casts a value to a type its caller says it is.
    ///
    /// For a collection of elements that were each read directly, handed back as the type that
    /// was asked for. Written where it is used, a cast from one array type to another is taken
    /// for a conversion of each element, and walks the array. Between two types the compiler
    /// knows nothing about, the same `as!` checks that the value is the type and hands it over
    /// as it is.
    ///
    /// Checked, unlike the casts of single values below. That the two types are one is the
    /// caller's word here, with nothing on the spot that says so, and a cast that stops the
    /// program when the word is broken is worth the two types it looks up to do it.
    ///
    /// - Precondition: `value` is a `Target`.
    fileprivate static func forceCast<Source, Target>(
        _ value: Source,
        to type: Target.Type
    ) -> Target {
        value as! Target
    }

    /// What stops reading a dictionary at a value that is not stored as the kind asked for.
    private struct KindMismatchError: Error {}

    /// Reads the elements of an array with `value`, or answers `nil` at the first element `value`
    /// does not read.
    @inline(always)
    fileprivate static func values<Value>(
        of elements: [PropertyListValue],
        _ value: (_ element: PropertyListValue) -> Value?
    ) -> [Value]? {
        var values = [Value]()
        values.reserveCapacity(elements.count)

        for element in elements {
            guard let value = value(element) else { return nil }

            values.append(value)
        }

        return values
    }

    /// Reads the values of a dictionary with `value`, or answers `nil` at the first one `value`
    /// does not read.
    ///
    /// Through `mapValues`, which keeps the keys and the table they are in as they are: nothing
    /// is hashed again to build the result.
    @inline(always)
    fileprivate static func values<Value>(
        of elements: [String: PropertyListValue],
        _ value: (_ element: PropertyListValue) -> Value?
    ) -> [String: Value]? {
        try? elements.mapValues { element throws(KindMismatchError) in
            guard let value = value(element) else { throw KindMismatchError() }

            return value
        }
    }

    /// The string a value is, or `nil` for any other value and for the one that stands for `nil`.
    @inline(always)
    fileprivate static func string(_ value: PropertyListValue) -> String? {
        value.isNull ? nil : value.string
    }

    /// The integer a value is, or `nil` for any other value and for an integer `Int` cannot hold.
    @inline(always)
    fileprivate static func int(_ value: PropertyListValue) -> Int? {
        value.integer.flatMap { Int(exactly: $0) }
    }

    /// Reads an array as single values of a kind a property list stores, or answers `nil` for
    /// any other `type` and for an array with an element not stored as that kind.
    ///
    /// What was read is handed back by `unsafeBitCast`, and each use of it is safe for the line
    /// above it: `Element` has just been compared with the type that was read, so `[Element]`
    /// is that array's own type, and a value has the layout of its own type. The comparison is
    /// of `Element` itself rather than of `type`, so that it holds whatever a caller passes.
    ///
    /// The checked cast was what stood here, and it looks both array types up in the runtime to
    /// compare them, for every collection: a fifth of decoding the tree of a hundred numbers.
    /// What a branch must keep is its comparison and its reader naming the same type. One that
    /// did not would no longer stop the program, and the tests read each kind both ways so
    /// that it cannot go unseen.
    fileprivate static func singleValues<Element>(
        of elements: [PropertyListValue],
        as type: Element.Type
    ) -> [Element]? {
        if Element.self == String.self {
            return values(of: elements, string)
                .map { unsafe unsafeBitCast($0, to: [Element].self) }
        }

        if Element.self == Int.self {
            return values(of: elements, int)
                .map { unsafe unsafeBitCast($0, to: [Element].self) }
        }

        if Element.self == Double.self {
            return values(of: elements, \.real)
                .map { unsafe unsafeBitCast($0, to: [Element].self) }
        }

        if Element.self == Bool.self {
            return values(of: elements, \.bool)
                .map { unsafe unsafeBitCast($0, to: [Element].self) }
        }

        if Element.self == Date.self {
            return values(of: elements, \.date)
                .map { unsafe unsafeBitCast($0, to: [Element].self) }
        }

        if Element.self == Data.self {
            return values(of: elements, \.data)
                .map { unsafe unsafeBitCast($0, to: [Element].self) }
        }

        return nil
    }

    /// Reads a dictionary as single values of a kind a property list stores, or answers `nil` for
    /// any other `type` and for a dictionary with a value not stored as that kind.
    ///
    /// Handed back by `unsafeBitCast` under a comparison of `Value`, as an array is and for the
    /// reason given there.
    fileprivate static func singleValues<Value>(
        of elements: [String: PropertyListValue],
        as type: Value.Type
    ) -> [String: Value]? {
        if Value.self == String.self {
            return values(of: elements, string)
                .map { unsafe unsafeBitCast($0, to: [String: Value].self) }
        }

        if Value.self == Int.self {
            return values(of: elements, int)
                .map { unsafe unsafeBitCast($0, to: [String: Value].self) }
        }

        if Value.self == Double.self {
            return values(of: elements, \.real)
                .map { unsafe unsafeBitCast($0, to: [String: Value].self) }
        }

        if Value.self == Bool.self {
            return values(of: elements, \.bool)
                .map { unsafe unsafeBitCast($0, to: [String: Value].self) }
        }

        if Value.self == Date.self {
            return values(of: elements, \.date)
                .map { unsafe unsafeBitCast($0, to: [String: Value].self) }
        }

        if Value.self == Data.self {
            return values(of: elements, \.data)
                .map { unsafe unsafeBitCast($0, to: [String: Value].self) }
        }

        return nil
    }
}

// MARK: - Elements read directly

// Whether a collection's element type is itself read directly is asked once for the collection,
// since asking is a search of the runtime's conformances. The answer is a type known only when
// the program runs, and these are what it is opened into: inside, the element type has a name,
// and the collection of it is cast to what the caller is returning before it leaves. Handed back
// as a collection of that element type, it would arrive as a collection of existentials, and the
// cast back would convert it element by element.
extension PropertyListValueDecoder {
    /// Reads each element of an array as `elementType`, and hands the array back as `resultType`.
    ///
    /// - Precondition: `Result` is `[Element]`.
    fileprivate static func decodeElements<Element, Result>(
        of values: [PropertyListValue],
        as elementType: Element.Type,
        in decoder: _Decoder,
        returning resultType: Result.Type
    ) throws -> Result where Element: PropertyListDirectlyDecodable {
        var elements = [Element]()
        elements.reserveCapacity(values.count)

        for index in values.indices {
            elements.append(
                try Element.decode(
                    values[index],
                    in: decoder,
                    forKey: PropertyListCodingKey.index(index)
                )
            )
        }

        return forceCast(elements, to: resultType)
    }

    /// Reads each value of a dictionary as `valueType`, and hands the dictionary back as
    /// `resultType`.
    ///
    /// - Precondition: `Result` is `[String: Value]`.
    fileprivate static func decodeElements<Value, Result>(
        of values: [String: PropertyListValue],
        as valueType: Value.Type,
        in decoder: _Decoder,
        returning resultType: Result.Type
    ) throws -> Result where Value: PropertyListDirectlyDecodable {
        var elements = [String: Value](minimumCapacity: values.count)

        for (key, value) in values {
            elements[key] = try Value.decode(
                value,
                in: decoder,
                forKey: PropertyListDictionaryCodingKey(stringValue: key)
            )
        }

        return forceCast(elements, to: resultType)
    }
}

// MARK: - Conformances

extension Array: PropertyListDirectlyDecodable where Element: Decodable {
    /// Reads an array, each element under the key its position makes, as an unkeyed container
    /// would have handed them over.
    static func decode(
        _ value: PropertyListValue,
        in decoder: PropertyListValueDecoder._Decoder?,
        forKey key: (any CodingKey)?
    ) throws -> [Element] {
        guard case .array(let values) = value else {
            return try PropertyListValueDecoder.decodeByInitializing(
                Self.self,
                from: value,
                in: decoder,
                forKey: key
            )
        }

        if let elements = PropertyListValueDecoder.singleValues(of: values, as: Element.self) {
            return elements
        }

        // The decoder an element is found in: the one `init(from:)` would have been handed, so
        // an element's path is this array's and then its own position.
        let decoder = PropertyListValueDecoder.decoder(for: value, in: decoder, forKey: key)

        if let type = Element.self as? any PropertyListDirectlyDecodable.Type {
            return try PropertyListValueDecoder.decodeElements(
                of: values,
                as: type,
                in: decoder,
                returning: Self.self
            )
        }

        var elements = [Element]()
        elements.reserveCapacity(values.count)

        for index in values.indices {
            elements.append(
                try PropertyListValueDecoder.unwrap(
                    values[index],
                    as: Element.self,
                    in: decoder,
                    forKey: PropertyListCodingKey.index(index),
                    mayBeDirectlyDecodable: false
                )
            )
        }

        return elements
    }
}

// Keyed by `String` alone. A dictionary keyed by anything else is stored some other way — by
// integers spelled out, by what a `CodingKeyRepresentable` key spells, or as an array of keys and
// values in turn — and each of those is the standard library's to read.
extension Dictionary: PropertyListDirectlyDecodable where Key == String, Value: Decodable {
    /// Reads a dictionary, each value under its key, as a keyed container would have handed
    /// them over.
    static func decode(
        _ value: PropertyListValue,
        in decoder: PropertyListValueDecoder._Decoder?,
        forKey key: (any CodingKey)?
    ) throws -> [String: Value] {
        guard case .dictionary(let values) = value else {
            return try PropertyListValueDecoder.decodeByInitializing(
                Self.self,
                from: value,
                in: decoder,
                forKey: key
            )
        }

        if let elements = PropertyListValueDecoder.singleValues(of: values, as: Value.self) {
            return elements
        }

        // The decoder a value is found in: the one `init(from:)` would have been handed, so a
        // value's path is this dictionary's and then its own key.
        let decoder = PropertyListValueDecoder.decoder(for: value, in: decoder, forKey: key)

        if let type = Value.self as? any PropertyListDirectlyDecodable.Type {
            return try PropertyListValueDecoder.decodeElements(
                of: values,
                as: type,
                in: decoder,
                returning: Self.self
            )
        }

        var elements = [String: Value](minimumCapacity: values.count)

        for (key, value) in values {
            elements[key] = try PropertyListValueDecoder.unwrap(
                value,
                as: Value.self,
                in: decoder,
                forKey: PropertyListDictionaryCodingKey(stringValue: key),
                mayBeDirectlyDecodable: false
            )
        }

        return elements
    }
}

extension Optional: PropertyListDirectlyDecodable where Wrapped: Decodable {
    /// Reads `nil` for the value that stands for it, and the wrapped type from any other.
    ///
    /// With no decoder made for the optional: the wrapped value is read where the optional was
    /// found, which is the path a decoder for the optional would have reported.
    static func decode(
        _ value: PropertyListValue,
        in decoder: PropertyListValueDecoder._Decoder?,
        forKey key: (any CodingKey)?
    ) throws -> Wrapped? {
        guard !value.isNull else { return nil }

        return try PropertyListValueDecoder.unwrap(
            value,
            as: Wrapped.self,
            in: decoder,
            forKey: key
        )
    }
}
