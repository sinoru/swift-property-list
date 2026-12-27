//
//  PropertyListValueDecoder.swift
//  PropertyListValueCoder
//

// For `Date` and `Data`, which the specializations of `decode(_:from:)` name.
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
public import PropertyListValue

/// Decodes a `Decodable` value out of a ``PropertyListValue``.
///
/// This is what `PropertyListDecoder` would be if it took a property list rather than the bytes of
/// one. Nothing here parses: the tree is already a tree, so a value that came out of `UserDefaults`
/// is read once instead of being serialized to `Data` and scanned back.
///
/// Where it reads a number differently from `PropertyListDecoder`, it does so on purpose. A property
/// list keeps no `Int`/`Float`/`Double` distinction — every number is `<integer>` or `<real>` — so
/// asking for one and finding the other is not a mismatch, and refusing it would drop a value
/// another writer meant as a number. `PropertyListDecoder` refuses; this converts, at every depth
/// rather than only at the top:
///
/// - An integer type reads a `<real>` by truncating toward zero, and a value it cannot hold — or a
///   NaN — is an error rather than a trap.
/// - A floating-point type reads whatever is stored, without requiring the result to be exact.
///   `PropertyListDecoder` would reject `1.1` read as a `Float`, since it has no binary32 form.
/// - `Bool` reads `<true/>`, `<false/>`, and a number that is exactly `0` or `1`. Anything else is a
///   mismatch, including the non-zero numbers `bool(forKey:)` would flatten into `true`.
///
/// Everything else is read strictly: a string is a string, and a value of an unrelated kind is an
/// error.
public struct PropertyListValueDecoder: Sendable {
    /// Creates a decoder. There is nothing to configure.
    public init() {}

    // Specialized for the six kinds of single value a property list stores. A caller in another
    // module cannot see this to have it specialized for the type it asks for, so it runs for a
    // type known only when the program runs, and reading a stored `Int` was mostly finding out
    // that it was one: 348 instructions, where the specialization takes 154.
    //
    // Those six and no more, in the order `unwrap` asks about them. A type that is none of them
    // is turned away by each in turn before it is read, which costs it 35 instructions for six.
    // With the arrays and dictionaries of each as well it cost 260, to take two fifths off
    // decoding the tree of an array of numbers, and an array of numbers in hand as an object is
    // read by `decode(_:fromPropertyList:)` without a tree at all. On that one, and on what it
    // reads a collection with, the same specializations gained nothing.
    /// Decodes a value of the given type from a property list value.
    ///
    /// - Parameters:
    ///   - type: The type to decode.
    ///   - value: The property list value to read.
    /// - Returns: The decoded value.
    /// - Throws: A `DecodingError` when the value cannot be read as `type`.
    @specialized(where T == Int)
    @specialized(where T == String)
    @specialized(where T == Double)
    @specialized(where T == Bool)
    @specialized(where T == Date)
    @specialized(where T == Data)
    public func decode<T>(_ type: T.Type, from value: PropertyListValue) throws -> T where T: Decodable {
        try Self.unwrap(value, as: type, in: nil, forKey: nil)
    }

    // Where the bridge to Foundation's `Any` is: on Apple platforms always, and elsewhere behind
    // the `ValueFoundation` trait, as ``PropertyListValue/init(propertyList:)`` is.
#if ValueFoundation || !canImport(FoundationEssentials)
    /// Decodes a value of the given type from the `Any` that `UserDefaults.object(forKey:)` and
    /// `PropertyListSerialization` deal in.
    ///
    /// What is decoded is what ``decode(_:from:)`` decodes from the
    /// ``PropertyListValue/init(propertyList:)`` of the same object, and a value that cannot be
    /// read is the same error. This is the one to call with an object in hand, because it does
    /// not always go by way of a `PropertyListValue`: on Apple platforms an array, or a
    /// dictionary keyed by `String`, of `String`, `Int`, `Double`, `Bool`, `Date` or `Data` is
    /// read from the object into the collection asked for, where each element is stored as that
    /// kind. Every other type, and a collection with anything else in it, is walked into a
    /// `PropertyListValue` and decoded from there.
    ///
    /// - Parameters:
    ///   - type: The type to decode.
    ///   - propertyList: The property list to read.
    /// - Returns: The decoded value.
    /// - Throws: `DecodingError.dataCorrupted` when `propertyList` is not a property list — a
    ///   type the format cannot hold, or a collection with one nested somewhere inside it — and
    ///   a `DecodingError` when it cannot be read as `type`.
    public func decode<T>(
        _ type: T.Type,
        fromPropertyList propertyList: Any
    ) throws -> T where T: Decodable {
#if canImport(ObjectiveC)
        // Every collection read from the object is a pointer wide, so this one comparison
        // turns most types away without a call. The error says only that this is not the way to
        // read `propertyList` as `type`, and what follows is the other way.
        if MemoryLayout<T>.size == MemoryLayout<Int>.size {
            do throws(PropertyListValue.NotACollectionOfSingleValuesError) {
                return try PropertyListValue.collectionOfSingleValues(
                    type,
                    fromPropertyList: propertyList
                )
            } catch {}
        }
#endif

        guard let value = PropertyListValue(propertyList: propertyList) else {
            throw Self.dataCorrupted(
                "The given object was not a valid property list.",
                in: nil,
                forKey: nil
            )
        }

        return try decode(type, from: value)
    }
#endif
}
