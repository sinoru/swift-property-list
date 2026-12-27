//
//  PropertyListValue+CollectionOfSingleValues.swift
//  PropertyList
//

// Where the bridge to Foundation's `Any` is compiled, and what it reads is an Objective-C object;
// see `PropertyListValue+Any.swift` for the first half of that. Away from Darwin a property list
// is a tree of Swift values already, and reading one of those is another piece of work.
#if (ValueFoundation || !canImport(FoundationEssentials)) && canImport(ObjectiveC)

import CoreFoundationKit
import Foundation

extension PropertyListValue {
    /// The error for a property list that is not read as a collection of single values: a type
    /// that is not one, or an object that is not stored entirely as the type holds it.
    package struct NotACollectionOfSingleValuesError: Error {
        /// Creates the error.
        package init() {}
    }

    /// What stops reading a collection at an element that is not stored as the kind asked for.
    private struct KindMismatchError: Error {}

    /// Reads a property list as an array or a dictionary of single values of one kind, straight
    /// from the object Foundation handed over.
    ///
    /// A `PropertyListValue` made of such a collection is a tree built to be taken apart again:
    /// a case for every element, and for every date a box, only for a decoder to look at each
    /// case and put its payload in the collection that was asked for. Read from the object, an
    /// element goes from the `CFNumber` or the `CFDate` it is to where it ends up, and a hundred
    /// dates are read in a third of what a cast of the same array takes.
    ///
    /// What is read is what ``init(propertyList:)`` and then the decoder's own reading of single
    /// values would have come to, and nothing they would not: each element has to be stored as
    /// the kind `type` holds. A number of another kind, which the decoder converts, the string
    /// that stands for `nil`, an element of some other kind and anything that is not a property
    /// list all end the reading with no answer, and the collection is left to be read the general
    /// way, which converts what it can and reports what it cannot.
    ///
    /// - Parameters:
    ///   - type: The type to read. Only an array, or a dictionary keyed by `String`, of `String`,
    ///     `Int`, `Double`, `Bool`, `Date` or `Data` is read; any other type is an error.
    ///   - propertyList: The object `UserDefaults` or `PropertyListSerialization` handed over.
    /// - Returns: The collection.
    /// - Throws: `NotACollectionOfSingleValuesError` where `propertyList` is not one stored
    ///   entirely as `type` holds it. Thrown rather than answered as `nil` for what an optional
    ///   costs here: this is not specialized for the type it is asked about, and an optional of a
    ///   type known only when the program runs is looked up in the runtime's metadata on every
    ///   call, whichever way the call goes. That added a tenth to reading a stored enumeration,
    ///   which was never going to be read here.
    package static func collectionOfSingleValues<T>(
        _ type: T.Type,
        fromPropertyList propertyList: Any
    ) throws(NotACollectionOfSingleValuesError) -> T {
        // The type is asked about before the object is. Which type was asked for costs a few
        // comparisons, and for a type that is none of these the object is then told apart once,
        // by whoever reads it the general way, rather than here as well.
        //
        // Safe, every `as!` below: each is under the comparison that says `T` is the type of
        // what was just read. Cast to a type the compiler knows nothing about, the collection is
        // checked to be that type and handed back as it is, where a cast written between two
        // array types would be taken for a conversion of each element.
        if type == [String].self {
            if let values = values(ofArray: propertyList, storedString) {
                return values as! T
            }

            throw NotACollectionOfSingleValuesError()
        }

        if type == [Int].self {
            if let values = values(ofArray: propertyList, storedInt) {
                return values as! T
            }

            throw NotACollectionOfSingleValuesError()
        }

        if type == [Double].self {
            if let values = values(ofArray: propertyList, storedDouble) {
                return values as! T
            }

            throw NotACollectionOfSingleValuesError()
        }

        if type == [Bool].self {
            if let values = values(ofArray: propertyList, storedBool) {
                return values as! T
            }

            throw NotACollectionOfSingleValuesError()
        }

        if type == [Date].self {
            if let values = values(ofArray: propertyList, storedDate) {
                return values as! T
            }

            throw NotACollectionOfSingleValuesError()
        }

        if type == [Data].self {
            if let values = values(ofArray: propertyList, storedData) {
                return values as! T
            }

            throw NotACollectionOfSingleValuesError()
        }

        if type == [String: String].self {
            if let values = values(ofDictionary: propertyList, storedString) {
                return values as! T
            }

            throw NotACollectionOfSingleValuesError()
        }

        if type == [String: Int].self {
            if let values = values(ofDictionary: propertyList, storedInt) {
                return values as! T
            }

            throw NotACollectionOfSingleValuesError()
        }

        if type == [String: Double].self {
            if let values = values(ofDictionary: propertyList, storedDouble) {
                return values as! T
            }

            throw NotACollectionOfSingleValuesError()
        }

        if type == [String: Bool].self {
            if let values = values(ofDictionary: propertyList, storedBool) {
                return values as! T
            }

            throw NotACollectionOfSingleValuesError()
        }

        if type == [String: Date].self {
            if let values = values(ofDictionary: propertyList, storedDate) {
                return values as! T
            }

            throw NotACollectionOfSingleValuesError()
        }

        if type == [String: Data].self {
            if let values = values(ofDictionary: propertyList, storedData) {
                return values as! T
            }

            throw NotACollectionOfSingleValuesError()
        }

        throw NotACollectionOfSingleValuesError()
    }

    // MARK: - Collections

    // Each answers a collection of the element type itself rather than of the type the caller is
    // returning. Carried through as a type parameter, the result kept these from being
    // specialized for what they hold, and a dictionary took nearly twice as long to fill.
    //
    // `@inline(__always)` on these and on the readers below, where `@inline(always)` is the
    // spelling the language has had since Swift 6.3. That one builds here, and with it an array
    // of numbers took 6 to 8% longer to read, on all of them and on the readers alone. Nothing
    // else in the package was measured to differ, and everything else uses the official one.

    /// Reads each element of an array with `value`, or answers `nil` for an object that is not an
    /// array and at the first element `value` does not read.
    @inline(__always)
    private static func values<Value>(
        ofArray propertyList: Any,
        _ value: (
            _ element: borrowing CoreFoundationValue.Borrowed
        ) throws(KindMismatchError) -> Value
    ) -> [Value]? {
        // The object is a caller's, so it is told apart by the initializer that turns a proxy
        // away, as ``init(propertyList:)`` does.
        guard case .array(let elements)? = CoreFoundationValue(propertyList as AnyObject) else {
            return nil
        }

        var values = [Value]()
        values.reserveCapacity(elements.count)

        do throws(KindMismatchError) {
            try elements.borrowingForEach { element throws(KindMismatchError) in
                values.append(try value(element))
            }
        } catch {
            return nil
        }

        return values
    }

    /// Reads each value of a dictionary with `value`, or answers `nil` for an object that is not
    /// a dictionary, at the first key that is not a string and at the first value `value` does
    /// not read.
    @inline(__always)
    private static func values<Value>(
        ofDictionary propertyList: Any,
        _ value: (
            _ element: borrowing CoreFoundationValue.Borrowed
        ) throws(KindMismatchError) -> Value
    ) -> [String: Value]? {
        guard case .dictionary(let elements)? = CoreFoundationValue(propertyList as AnyObject)
        else {
            return nil
        }

        var values = [String: Value](minimumCapacity: elements.count)

        do throws(KindMismatchError) {
            try elements.borrowingForEach { key, element throws(KindMismatchError) in
                switch key {
                case .string(let key):
                    values[key.withObject { $0 as String }] = try value(element)
                default:
                    throw KindMismatchError()
                }
            }
        } catch {
            return nil
        }

        return values
    }

    // MARK: - Single values

    /// The string an element is stored as.
    ///
    /// - Throws: `KindMismatchError` for an element of any other kind, and for the string that
    ///   stands for `nil`, which is no string to a reader that was not asked for an optional.
    @inline(__always)
    private static func storedString(
        _ element: borrowing CoreFoundationValue.Borrowed
    ) throws(KindMismatchError) -> String {
        switch element {
        case .string(let string):
            let string = string.withObject { $0 as String }

            guard !isNull(string) else { throw KindMismatchError() }

            return string
        default:
            throw KindMismatchError()
        }
    }

    /// The integer an element is stored as.
    ///
    /// - Throws: `KindMismatchError` for an element of any other kind, a floating-point number and
    ///   a Boolean among them, and for an integer `Int` cannot hold.
    @inline(__always)
    private static func storedInt(
        _ element: borrowing CoreFoundationValue.Borrowed
    ) throws(KindMismatchError) -> Int {
        switch element {
        case .number(let number):
            guard case .integer(let value)? = number.value, let value = Int(exactly: value) else {
                throw KindMismatchError()
            }

            return value
        default:
            throw KindMismatchError()
        }
    }

    /// The floating-point number an element is stored as.
    ///
    /// - Throws: `KindMismatchError` for an element of any other kind, an integer among them.
    @inline(__always)
    private static func storedDouble(
        _ element: borrowing CoreFoundationValue.Borrowed
    ) throws(KindMismatchError) -> Double {
        switch element {
        case .number(let number):
            guard case .floatingPoint(let value)? = number.value else { throw KindMismatchError() }

            return value
        default:
            throw KindMismatchError()
        }
    }

    /// The Boolean an element is stored as.
    ///
    /// - Throws: `KindMismatchError` for an element of any other kind, a number among them.
    @inline(__always)
    private static func storedBool(
        _ element: borrowing CoreFoundationValue.Borrowed
    ) throws(KindMismatchError) -> Bool {
        switch element {
        case .boolean(let value):
            return value
        default:
            throw KindMismatchError()
        }
    }

    /// The date an element is stored as.
    ///
    /// - Throws: `KindMismatchError` for an element of any other kind.
    @inline(__always)
    private static func storedDate(
        _ element: borrowing CoreFoundationValue.Borrowed
    ) throws(KindMismatchError) -> Date {
        switch element {
        case .date(let date):
            return date.withObject { $0 as Date }
        default:
            throw KindMismatchError()
        }
    }

    /// The data an element is stored as.
    ///
    /// - Throws: `KindMismatchError` for an element of any other kind.
    @inline(__always)
    private static func storedData(
        _ element: borrowing CoreFoundationValue.Borrowed
    ) throws(KindMismatchError) -> Data {
        switch element {
        case .data(let data):
            return data.withObject { $0 as Data }
        default:
            throw KindMismatchError()
        }
    }
}

#endif
