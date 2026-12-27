//
//  StoredValueBenchmarks.swift
//  PropertyListBenchmarks
//

import Benchmark
import Foundation
import PropertyList

/// What reading a stored value into a Swift type costs, for each kind of value a property list
/// holds, and where in the read the cost is.
///
/// The coder benchmarks read one structure and the reading benchmarks walk one document, which is
/// enough to hold this package against what it replaced and not enough to say what a read costs:
/// that depends on what is stored. A scalar is one node of a tree. A collection is a node for
/// every element, built and then decoded again, and a dictionary is keyed on the way in and keyed
/// once more on the way out.
///
/// So the values are spread over what a property list can hold rather than chosen for one case:
/// an array and a dictionary of each kind of leaf, two of the arrays at a tenth and at ten times
/// the size, collections of collections, and the values an encoder has to make a property list
/// out of. A value is read four ways, and two kinds of value fewer than that.
///
/// - The cast, `object as? T`, which is what a reader without this package writes and what
///   Foundation's own bridging costs for the same object. It is the number the others are held
///   against. It is not always the same answer — it takes a stored `<true/>` for a number — but
///   for every value here it is, and a benchmark does not start unless it is.
/// - The whole read, `decode(_:fromPropertyList:)`: the object walked into a tree and the tree
///   decoded, or for a collection of one kind of single value on Apple platforms, the object
///   read into the collection with no tree between them.
/// - The walk on its own, and the decoding on its own off a tree built beforehand, so that the
///   whole is not one opaque number and a change to either half shows where it was made. For a
///   collection read with no tree the two are what the whole would have been, and the whole is
///   less than their sum.
///
/// A value that is encoded has no cast beside it, since no cast reads one. The arrays of another
/// size are read whole and by a cast alone: those two are enough to say what a size changes, and
/// the halves are measured at the size every other collection has.
func registerStoredValueBenchmarks() {
    registerLeafCollectionBenchmarks()
    registerSizedCollectionBenchmarks()
    registerNestedCollectionBenchmarks()
    registerEncodedValueBenchmarks()
}

/// Registers the benchmarks that read one stored value: by a cast, by the whole of the value
/// coder, and by each half of it.
///
/// What is stored is what ``PropertyListValueEncoder`` writes for the value, which for a value
/// that is a property list already is the value itself. Every way of reading it is checked
/// against `value` before any is measured; a reading that came back `nil` or as something else
/// would still be timed, and the number would be of a miss.
///
/// - Parameters:
///   - name: What is read, as it follows "a stored" in the benchmarks' names.
///   - value: The value the stored one reads as.
///   - besideCast: Whether to measure the cast as well. `false` for a value that was encoded,
///     which no cast reads.
///   - inParts: Whether to measure the walk and the decoding on their own as well as together.
private func registerStoredValueBenchmarks<T>(
    of name: String,
    _ value: T,
    besideCast: Bool = true,
    inParts: Bool = true
) where T: Codable & Equatable {
    // The object a source hands back for the value, once it is known to read as the value.
    let makeObject = { (source: Source) throws -> Any in
        let object = try source.object(for: PropertyListValueEncoder().encode(value).propertyList)

        guard
            let tree = PropertyListValue(propertyList: object),
            try PropertyListValueDecoder().decode(T.self, from: tree) == value,
            try PropertyListValueDecoder().decode(T.self, fromPropertyList: object) == value
        else {
            throw FixtureError.readsDifferently("the value coder")
        }

        return object
    }

    if besideCast {
        // From what `PropertyListSerialization` builds alone. Where `UserDefaults` hands back
        // something else, what a cast of that costs is a question about `UserDefaults`.
        Benchmark("Cast a stored \(name)") { benchmark, object in
            for _ in benchmark.scaledIterations {
                blackHole(object as? T)
            }
        } setup: { () throws -> Any in
            let object = try makeObject(.serialization)

            guard object as? T == value else {
                throw FixtureError.readsDifferently("a cast")
            }

            return object
        }
    }

    for source in Source.allCases {
        Benchmark("Decode a stored \(name)\(source.qualifier)") { benchmark, object in
            for _ in benchmark.scaledIterations {
                blackHole(try? PropertyListValueDecoder().decode(T.self, fromPropertyList: object))
            }
        } setup: {
            try makeObject(source)
        }

        guard inParts else { continue }

        Benchmark("Walk a stored \(name)\(source.qualifier)") { benchmark, object in
            for _ in benchmark.scaledIterations {
                blackHole(PropertyListValue(propertyList: object))
            }
        } setup: {
            try makeObject(source)
        }
    }

    guard inParts else { return }

    // The tree is the same whichever source the object came from, so the second half of the read
    // is measured once.
    Benchmark("Decode the tree of a stored \(name)") { benchmark, tree in
        for _ in benchmark.scaledIterations {
            blackHole(try? PropertyListValueDecoder().decode(T.self, from: tree))
        }
    } setup: { () throws -> PropertyListValue in
        guard let tree = PropertyListValue(propertyList: try makeObject(.serialization)) else {
            throw FixtureError.readsDifferently("the value coder")
        }

        return tree
    }
}

/// Registers the benchmarks that read a collection of leaves: an array and a dictionary of each
/// kind, a hundred elements each.
///
/// The kinds are not interchangeable. A collection of strings, dates or data reads the same
/// through a cast as through the decoder; one of numbers or booleans does not, since the cast
/// takes a stored `<true/>` for a number and the decoder refuses it. A shortcut for the first
/// group is therefore closed to the second, and what the two cost has to be read apart.
private func registerLeafCollectionBenchmarks() {
    let count = 100

    registerStoredValueBenchmarks(of: "array of \(count) Bools", array(of: count, Leaf.bool))
    registerStoredValueBenchmarks(of: "array of \(count) Ints", array(of: count, Leaf.int))
    registerStoredValueBenchmarks(of: "array of \(count) Doubles", array(of: count, Leaf.double))
    registerStoredValueBenchmarks(of: "array of \(count) Strings", array(of: count, Leaf.string))
    registerStoredValueBenchmarks(of: "array of \(count) Dates", array(of: count, Leaf.date))
    registerStoredValueBenchmarks(of: "array of \(count) Data values", array(of: count, Leaf.data))

    registerStoredValueBenchmarks(
        of: "dictionary of \(count) Bools",
        dictionary(of: count, Leaf.bool)
    )
    registerStoredValueBenchmarks(
        of: "dictionary of \(count) Ints",
        dictionary(of: count, Leaf.int)
    )
    registerStoredValueBenchmarks(
        of: "dictionary of \(count) Doubles",
        dictionary(of: count, Leaf.double)
    )
    registerStoredValueBenchmarks(
        of: "dictionary of \(count) Strings",
        dictionary(of: count, Leaf.string)
    )
    registerStoredValueBenchmarks(
        of: "dictionary of \(count) Dates",
        dictionary(of: count, Leaf.date)
    )
    registerStoredValueBenchmarks(
        of: "dictionary of \(count) Data values",
        dictionary(of: count, Leaf.data)
    )
}

/// Registers the benchmarks that read two of the arrays at a tenth and at ten times the size.
///
/// Three sizes are what separate the part of a read that is paid once from the part paid for
/// every element. The whole read and the cast are enough to draw that line, so the halves are
/// left to the size they are already measured at.
private func registerSizedCollectionBenchmarks() {
    for count in [10, 1_000] {
        registerStoredValueBenchmarks(
            of: "array of \(count) Ints",
            array(of: count, Leaf.int),
            inParts: false
        )
        registerStoredValueBenchmarks(
            of: "array of \(count) Strings",
            array(of: count, Leaf.string),
            inParts: false
        )
    }
}

/// Registers the benchmarks that read a collection of collections: the same hundred leaves, a
/// level further down.
private func registerNestedCollectionBenchmarks() {
    registerStoredValueBenchmarks(
        of: "dictionary of 10 arrays of 10 Strings",
        dictionary(of: 10) { _ in array(of: 10, Leaf.string) }
    )
    registerStoredValueBenchmarks(
        of: "array of 10 dictionaries of 10 Ints",
        array(of: 10) { _ in dictionary(of: 10, Leaf.int) }
    )
}

/// Registers the benchmarks that read a value an encoder made a property list out of: an
/// enumeration stored as the string behind it, a structure stored as a dictionary, an array of
/// those, and an array with the sentinel a `nil` inside one is written as.
///
/// Nothing is beside them. No cast reads any of these, and what a reader without this package
/// would write instead is a different initializer for each type rather than a line to measure.
private func registerEncodedValueBenchmarks() {
    registerStoredValueBenchmarks(of: "enumeration", Theme.dark, besideCast: false)

    registerStoredValueBenchmarks(
        of: "structure",
        Profile(name: "Jane Doe", age: 30, tags: ["swift", "macOS", "property-list"]),
        besideCast: false
    )

    // One in two leaves its optional out, so both halves of what a decoder does with it are in
    // every read.
    let profiles = array(of: 100) { index in
        Profile(
            name: Leaf.string(index),
            age: index,
            tags: ["swift", "macOS", "property-list"],
            nickname: index.isMultiple(of: 2) ? nil : "the \(index)th nickname"
        )
    }

    registerStoredValueBenchmarks(of: "array of 100 structures", profiles, besideCast: false)

    // One in ten is a `nil`, which a property list has no way to hold and an encoder writes as
    // the string `$null`.
    let optionalStrings = array(of: 100) { index in
        index.isMultiple(of: 10) ? nil : Leaf.string(index)
    }

    registerStoredValueBenchmarks(
        of: "array of 100 optional Strings",
        optionalStrings,
        besideCast: false
    )
}
