//
//  Fixtures.swift
//  PropertyListBenchmarks
//

import Foundation

/// Why a benchmark was not given the value it reads.
enum FixtureError: Error, CustomStringConvertible {
    /// The value did not come back out of the bytes it was serialized into.
    case cannotDeserialize
    /// `UserDefaults` would not open a suite to store the value in, or did not hand it back.
    case cannotStore
    /// A way of reading the value hands back something other than what the benchmark is of.
    case readsDifferently(String)

    /// What went wrong, as the harness reports a setup that threw.
    var description: String {
        switch self {
        case .cannotDeserialize:
            "A fixture did not come back out of the property list it was serialized into."
        case .cannotStore:
            "UserDefaults did not hand back the fixture stored in it."
        case .readsDifferently(let reading):
            "The fixture does not read as the value the benchmark is of through \(reading)."
        }
    }
}

/// What a collection fixture is made of: one maker for each kind of leaf a property list has,
/// handing back a different value at each index.
///
/// A string is long enough to need storage of its own rather than fitting inline, and a date and
/// a real carry a fraction so that neither is a value an integer could stand in for.
enum Leaf {
    /// A boolean that alternates with the index.
    static func bool(_ index: Int) -> Bool {
        index.isMultiple(of: 2)
    }

    /// The index as an integer.
    static func int(_ index: Int) -> Int {
        index
    }

    /// A real that is half past the index.
    static func double(_ index: Int) -> Double {
        Double(index) + 0.5
    }

    /// A string that names the index.
    static func string(_ index: Int) -> String {
        "the \(index)th element of the collection"
    }

    /// A date half a second past the index, counted from the reference date.
    static func date(_ index: Int) -> Date {
        Date(timeIntervalSinceReferenceDate: Double(index) + 0.5)
    }

    /// Sixteen bytes that repeat the index.
    static func data(_ index: Int) -> Data {
        Data(repeating: UInt8(truncatingIfNeeded: index), count: 16)
    }
}

/// An array of `count` elements, each made from its index.
func array<Element>(of count: Int, _ element: (_ index: Int) -> Element) -> [Element] {
    (0 ..< count).map(element)
}

/// A dictionary of `count` values, each made from its index and under a key of its own. The keys
/// are long enough to need storage of their own, as the strings are.
func dictionary<Value>(of count: Int, _ value: (_ index: Int) -> Value) -> [String: Value] {
    Dictionary(
        uniqueKeysWithValues: (0 ..< count).map { ("the \($0)th key of the dictionary", value($0)) }
    )
}

/// Where a stored object comes from, which decides what it is made of.
///
/// ``PropertyListValue/init(propertyList:)`` reads what `PropertyListSerialization` and
/// `UserDefaults.object(forKey:)` hand back, and whether those are one thing or two depends on
/// the platform.
///
/// On Darwin they are one. Both hand back the objects Foundation builds out of a property list's
/// bytes, CoreFoundation's own strings, numbers and collections, and a process that reads a key
/// it did not write finds the same classes under it — which was checked by starting one. A Swift
/// value handed over as it is would be a third thing, bridged on the way in, and nothing a
/// stored value ever is.
///
/// On swift-corelibs-foundation they are two, and far apart. `PropertyListSerialization` hands
/// back `NSNumber` for a number, `[Any]` and `[AnyHashable: Any]`. `UserDefaults` unboxes every
/// number into the Swift type that fits it and, in doing so, hands its collections back with an
/// optional around each element: `[Any?]` and `[AnyHashable: Any?]`. The walk takes a different
/// way through each, so each is measured.
enum Source: CaseIterable {
    /// What `PropertyListSerialization` builds out of a property list's bytes.
    case serialization

#if !canImport(ObjectiveC)
    /// What `UserDefaults.object(forKey:)` hands back, where that is not the same thing.
    case userDefaults
#endif

    /// What a benchmark's name says after the value, so that the two sources of one value are
    /// told apart in a report. Nothing for the source every platform has.
    var qualifier: String {
        switch self {
        case .serialization:
            ""
#if !canImport(ObjectiveC)
        case .userDefaults:
            " from UserDefaults"
#endif
        }
    }

    /// The object this source hands back for a property list.
    ///
    /// - Parameter propertyList: The value to store. Anything `PropertyListSerialization` can
    ///   write.
    /// - Returns: The same value as this source builds it.
    func object(for propertyList: Any) throws -> Any {
        let deserialized = try Self.deserializedObject(for: propertyList)

        switch self {
        case .serialization:
            return deserialized
#if !canImport(ObjectiveC)
        case .userDefaults:
            return try Self.defaultsObject(for: deserialized)
#endif
        }
    }

    /// A property list sent through `PropertyListSerialization` and back.
    ///
    /// Inside a single-element array on the way, because a serializer is not obliged to take a
    /// fragment as the root of a property list and a fixture may be one.
    private static func deserializedObject(for propertyList: Any) throws -> Any {
        let data = try PropertyListSerialization.data(
            fromPropertyList: [propertyList],
            format: .binary,
            options: 0
        )

        guard
            let list = try unsafe PropertyListSerialization.propertyList(from: data, format: nil)
                as? [Any],
            let deserialized = list.first
        else {
            throw FixtureError.cannotDeserialize
        }

        return deserialized
    }

#if !canImport(ObjectiveC)
    /// A property list stored in a `UserDefaults` suite and read back out of it.
    ///
    /// Asked of `UserDefaults` itself rather than put together by hand: the optional around each
    /// element is what one of its helpers happens to return, and a fixture that imitated it
    /// would go on imitating it after it changed. The suite is one nothing else uses and is
    /// emptied before this returns, by which time the object is in hand.
    private static func defaultsObject(for propertyList: Any) throws -> Any {
        let suiteName = "PropertyListBenchmarks.\(UUID().uuidString)"
        let key = "value"

        guard let userDefaults = UserDefaults(suiteName: suiteName) else {
            throw FixtureError.cannotStore
        }

        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        userDefaults.set(propertyList, forKey: key)

        guard let object = userDefaults.object(forKey: key) else {
            throw FixtureError.cannotStore
        }

        return object
    }
#endif
}
