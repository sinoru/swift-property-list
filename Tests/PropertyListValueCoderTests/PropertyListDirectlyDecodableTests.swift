//
//  PropertyListDirectlyDecodableTests.swift
//  PropertyListValueCoderTests
//

import Foundation
import Testing

import PropertyListTestSupport
import PropertyListValue
import PropertyListValueCoder

/// A value read through its type's own `init(from:)`.
///
/// The decoder reads an array, a dictionary and an optional itself only where it is asked for one
/// by type. Asked for this instead, it hands the wrapped type a decoder and the type reads
/// through the containers: the reading the direct one has to agree with.
private struct Reference<Value>: Decodable where Value: Decodable {
    /// What `Value.init(from:)` read.
    let value: Value

    /// Creates the value by handing `decoder` to `Value.init(from:)`.
    init(from decoder: any Decoder) throws {
        value = try Value(from: decoder)
    }
}

/// A value that keeps the path it was decoded at.
///
/// A coding path is otherwise only seen in an error. This shows the keys a value that decodes
/// itself is handed, with the integer of each as well as its string.
private struct PathRecorder: Decodable, Equatable {
    /// Each key of the path as `string|integer`, with `-` for a key that has no integer.
    let path: [String]

    /// Creates the record of `decoder`'s coding path, and reads the integer it stands on.
    init(from decoder: any Decoder) throws {
        path = decoder.codingPath.map(spelling(of:))
        _ = try decoder.singleValueContainer().decode(Int.self)
    }
}

/// A structure that decodes itself from a dictionary, with a collection and an optional in it.
private struct Entry: Decodable, Equatable {
    /// The entry's name, which puts a string under a key.
    var name: String
    /// The entry's counts, which put an array of numbers one level down.
    var counts: [Int]
    /// A note the entry may have, and the one property that can be left out.
    var note: String?
}

/// What reading a tree came to, in a form two readings can be compared by.
private enum Outcome<Value>: Equatable where Value: Equatable {
    /// The value that was read.
    case value(Value)
    /// The error that was thrown: its case with the type it names, and then where it was and
    /// what it said, as `at [path]: message`.
    case failure(kind: String, report: String)

    /// The outcome with nothing left in it that depends on which element was read first: a
    /// failure keeps its case and type, and loses where it was and what it said.
    ///
    /// A dictionary is walked in an order of its own, which two dictionaries of the same keys do
    /// not share. Where more than one of its values cannot be read, which of them is reported
    /// is whichever came first.
    var withoutPlace: Outcome {
        switch self {
        case .value:
            self
        case .failure(let kind, _):
            .failure(kind: kind, report: "")
        }
    }
}

/// A key as `string|integer`, with `-` for a key that has no integer.
private func spelling(of key: any CodingKey) -> String {
    "\(key.stringValue)|\(key.intValue.map(String.init) ?? "-")"
}

/// Runs `read` and tells what it came to.
private func outcome<Value>(of read: () throws -> Value) -> Outcome<Value> {
    /// Where an error was and what it said, as `at [path]: message`.
    func report(of context: DecodingError.Context) -> String {
        let path = context.codingPath.map(spelling(of:)).joined(separator: "/")

        return "at [\(path)]: \(context.debugDescription)"
    }

    do {
        return .value(try read())
    } catch let error as DecodingError {
        switch error {
        case .typeMismatch(let type, let context):
            return .failure(kind: "typeMismatch(\(type))", report: report(of: context))
        case .valueNotFound(let type, let context):
            return .failure(kind: "valueNotFound(\(type))", report: report(of: context))
        case .keyNotFound(let key, let context):
            return .failure(
                kind: "keyNotFound(\(spelling(of: key)))",
                report: report(of: context)
            )
        case .dataCorrupted(let context):
            return .failure(kind: "dataCorrupted", report: report(of: context))
        @unknown default:
            return .failure(kind: "unknown", report: "\(error)")
        }
    } catch {
        return .failure(kind: "not a DecodingError", report: "\(error)")
    }
}

/// That the collections and optionals ``PropertyListValueDecoder`` reads itself come out as their
/// own `init(from:)` reads them.
@Suite("PropertyListValueDecoder, reading a collection directly")
struct PropertyListDirectlyDecodableTests {
    /// The decoder every test reads through.
    private let decoder = PropertyListValueDecoder()

    /// A date every tree with one in it holds.
    private static let date = Date(timeIntervalSinceReferenceDate: 12.5)
    /// The data every tree with some in it holds.
    private static let data = Data([1, 2, 3])
    /// The string that stands for `nil`.
    private static let null = PropertyListValue.string("$null")
    /// A dictionary ``Entry`` reads.
    private static let entry = PropertyListValue.dictionary([
        "name": .string("a"),
        "counts": .array([.integer(1), .integer(2)]),
    ])
    /// A dictionary ``Entry`` refuses, two levels down.
    private static let brokenEntry = PropertyListValue.dictionary([
        "name": .string("a"),
        "counts": .array([.integer(1), .string("x")]),
    ])

    /// Trees of every shape a collection is stored as, and of shapes one is not: empty, of one
    /// kind, of mixed kinds, with a `nil` in them, with numbers that convert and numbers that do
    /// not fit, nested, and not a collection at all.
    private static let trees: [PropertyListValue] = [
        .array([]),
        .dictionary([:]),
        .array([.integer(1), .integer(2), .integer(3)]),
        .array([.integer(1), .real(2.7)]),
        .array([.integer(1), .bool(true)]),
        .array([.integer(1), null]),
        .array([.integer(1), .string("x")]),
        .array([.integer(1), .integer(300)]),
        .array([.integer(-1)]),
        .array([.unsignedInteger(UInt64.max)]),
        .array([.real(1.5), .integer(2)]),
        .array([.bool(true), .integer(1), .integer(0)]),
        .array([.bool(true), .integer(2)]),
        .array([.string("a"), .string("b")]),
        .array([.string("a"), null]),
        .array([null, null]),
        .array([.date(date), .date(date)]),
        .array([.date(date), .real(1)]),
        .array([.data(data), .data(data)]),
        .array([.data(data), .string("x")]),
        .array([.array([.integer(1)]), .array([.integer(2), .integer(3)])]),
        .array([.array([.integer(1)]), .array([.integer(2), .string("x")])]),
        .array([.array([.integer(1)]), null]),
        .array([.dictionary(["a": .integer(1)]), .dictionary(["b": .integer(2)])]),
        .array([.dictionary(["a": .integer(1)]), .dictionary(["b": .string("x")])]),
        .array([entry, entry]),
        .array([entry, brokenEntry]),
        .array([entry, .dictionary(["name": .string("a")])]),
        .dictionary(["a": .integer(1), "b": .integer(2)]),
        .dictionary(["a": .integer(1), "b": .real(2.9)]),
        .dictionary(["a": .string("x")]),
        .dictionary(["a": null]),
        .dictionary(["a": .integer(40_000)]),
        .dictionary(["a": .string("x"), "b": .string("y")]),
        .dictionary(["a": .real(1.5), "b": .real(2.5)]),
        .dictionary(["a": .bool(true), "b": .bool(false)]),
        .dictionary(["a": .date(date)]),
        .dictionary(["a": .data(data)]),
        .dictionary(["a": .array([.integer(1), .integer(2)])]),
        .dictionary(["a": .array([.integer(1), .string("x")])]),
        .dictionary(["a": .dictionary(["k": .date(date)])]),
        .dictionary(["a": .dictionary(["k": .string("x")])]),
        .dictionary(["a": entry, "b": entry]),
        .dictionary(["a": brokenEntry]),
        .dictionary(["1": .string("a"), "22": .string("b")]),
        .dictionary(["1": .integer(1), "22": .integer(2)]),
        .dictionary(["1": .string("a"), "x": .string("b")]),
        .dictionary(["12": .integer(7)]),
        .string("x"),
        null,
        .integer(1),
    ]

    /// Expects `tree` to read as `type` to what `type.init(from:)` reads it to: the same value,
    /// or the same error.
    private func expectDirectReadingMatchesInitFrom<Value>(
        of type: Value.Type,
        from tree: PropertyListValue,
        sourceLocation: SourceLocation = #_sourceLocation
    ) where Value: Decodable & Equatable {
        let direct = outcome { try decoder.decode(Value.self, from: tree) }
        let reference = outcome { try decoder.decode(Reference<Value>.self, from: tree).value }

        #expect(direct == reference, "\(Value.self) from \(tree)", sourceLocation: sourceLocation)
    }

    /// Every type a tree is read as: the types the decoder reads itself, types it reads only the
    /// elements of, and types it leaves alone. The six kinds a property list stores, numbers that
    /// are converted, optionals, nested collections, values that decode themselves and record
    /// where, and dictionaries keyed by something other than a string.
    private static var types: [any (Decodable & Equatable).Type] {
        [
            [Int].self,
            [String].self,
            [Double].self,
            [Bool].self,
            [Date].self,
            [Data].self,
            [Int8].self,
            [UInt64].self,
            [Float].self,
            [String?].self,
            [Int?].self,
            [[Int]].self,
            [[Int]?].self,
            [[String: Int]].self,
            [PropertyListValue].self,
            [PathRecorder].self,
            [PathRecorder?].self,
            [Entry].self,
            Set<Int>.self,
            [String: Int].self,
            [String: String].self,
            [String: Double].self,
            [String: Bool].self,
            [String: Date].self,
            [String: Data].self,
            [String: Int16].self,
            [String: String?].self,
            [String: [Int]].self,
            [String: [String: Date]].self,
            [String: PropertyListValue].self,
            [String: PathRecorder].self,
            [String: [PathRecorder]].self,
            [String: Entry].self,
            [Int: String].self,
            [Int: Int].self,
            [Int]?.self,
            [String: Int]?.self,
            String?.self,
        ]
    }

    /// Every tree reads the same both ways, as every type.
    @Test(arguments: trees)
    func readsACollectionAsItsOwnInitializerDoes(_ tree: PropertyListValue) {
        for type in Self.types {
            expectDirectReadingMatchesInitFrom(of: type, from: tree)
        }
    }

    /// A value that decodes itself inside a collection read directly is handed the keys the
    /// containers would have made: an element's position, and a dictionary's key with the
    /// integer it spells.
    @Test
    func handsAnElementThePathAContainerWouldHave() throws {
        let tree = PropertyListValue.dictionary([
            "12": .array([.integer(1), .integer(2)]),
        ])

        #expect(
            try decoder.decode([String: [PathRecorder]].self, from: tree) == [
                "12": [
                    PathRecorder(path: ["12|12", "Index 0|0"]),
                    PathRecorder(path: ["12|12", "Index 1|1"]),
                ],
            ]
        )
    }

    /// A number that is not one reads as itself. Held apart from the rest because it is equal to
    /// nothing, itself included, and two readings of it cannot be compared with `==`.
    @Test
    func readsANumberThatIsNotOne() throws {
        let array = try decoder.decode([Double].self, from: .array([.real(.nan)]))
        let dictionary = try decoder.decode(
            [String: Double].self,
            from: .dictionary(["a": .real(.nan)])
        )

        #expect(array.count == 1)
        #expect(array.first?.isNaN == true)
        #expect(dictionary.count == 1)
        #expect(dictionary["a"]?.isNaN == true)
    }

    // MARK: - Reading an object

    #if ValueFoundation || !canImport(FoundationEssentials)
    /// The objects a tree is handed over as: the Swift values a caller builds by hand, and what
    /// `PropertyListSerialization` builds from bytes, which on Apple platforms are Objective-C
    /// objects of CoreFoundation's own classes.
    ///
    /// The bytes are `PropertyListEncoder`'s and not `PropertyListSerialization`'s, which has to
    /// bridge every array it is handed to an `NSArray` and cannot where Foundation is linked
    /// statically (swiftlang/swift-corelibs-foundation#5580). The encoder refuses a tree that is
    /// not a collection, so each tree is written as the one element of an array and read back
    /// out of it.
    private func objects(for tree: PropertyListValue) throws -> [Any] {
        let data = try PropertyListValue.array([tree]).serialized(as: .binary)
        let list = try unsafe PropertyListSerialization.propertyList(from: data, format: nil)

        return [tree.propertyList, try #require((list as? [Any])?.first)]
    }

    /// Expects `object` to read as `type` to what the tree made of it reads as: the same value,
    /// or the same error.
    private func expectReadingAnObjectMatchesReadingItsTree<Value>(
        of type: Value.Type,
        from object: Any,
        sourceLocation: SourceLocation = #_sourceLocation
    ) where Value: Decodable & Equatable {
        let direct = outcome { try decoder.decode(Value.self, fromPropertyList: object) }
        let reference = outcome {
            try decoder.decode(Value.self, from: #require(PropertyListValue(propertyList: object)))
        }

        // Each reading walks the object into a tree of its own, and the dictionaries in the two
        // are not walked in the same order, so a failure is held to its case and type alone.
        #expect(
            direct.withoutPlace == reference.withoutPlace,
            "\(Value.self) from \(object)",
            sourceLocation: sourceLocation
        )
    }

    /// Every object reads the same as the tree made of it, as every type: where the object is
    /// read into the collection asked for without a tree, and where it is not.
    @Test(arguments: trees)
    func readsAnObjectAsItsTreeIsRead(_ tree: PropertyListValue) throws {
        for object in try objects(for: tree) {
            for type in Self.types {
                expectReadingAnObjectMatchesReadingItsTree(of: type, from: object)
            }
        }
    }

    /// A collection of each kind a property list stores is read to the values that were stored,
    /// from an object built by hand and from one Foundation built.
    @Test
    func readsACollectionOfEachStoredKindFromAnObject() throws {
        let date = Self.date
        let data = Self.data

        for object in try objects(for: .array([.string("a"), .string("b")])) {
            #expect(try decoder.decode([String].self, fromPropertyList: object) == ["a", "b"])
        }

        for object in try objects(for: .array([.integer(1), .integer(-2)])) {
            #expect(try decoder.decode([Int].self, fromPropertyList: object) == [1, -2])
        }

        for object in try objects(for: .array([.real(1.5), .real(-2)])) {
            #expect(try decoder.decode([Double].self, fromPropertyList: object) == [1.5, -2])
        }

        for object in try objects(for: .array([.bool(true), .bool(false)])) {
            #expect(try decoder.decode([Bool].self, fromPropertyList: object) == [true, false])
        }

        for object in try objects(for: .array([.date(date)])) {
            #expect(try decoder.decode([Date].self, fromPropertyList: object) == [date])
        }

        for object in try objects(for: .array([.data(data)])) {
            #expect(try decoder.decode([Data].self, fromPropertyList: object) == [data])
        }

        for object in try objects(for: .dictionary(["a": .date(date), "b": .date(date)])) {
            #expect(
                try decoder.decode([String: Date].self, fromPropertyList: object)
                    == ["a": date, "b": date]
            )
        }

        for object in try objects(for: .dictionary(["a": .integer(1), "b": .integer(2)])) {
            #expect(
                try decoder.decode([String: Int].self, fromPropertyList: object)
                    == ["a": 1, "b": 2]
            )
        }
    }

    /// What is not a collection is read from an object as well: a single value, and a structure.
    @Test
    func readsAnyTypeFromAnObject() throws {
        #expect(try decoder.decode(Int.self, fromPropertyList: 42) == 42)
        #expect(try decoder.decode(String?.self, fromPropertyList: "$null") == nil)

        for object in try objects(for: Self.entry) {
            #expect(
                try decoder.decode(Entry.self, fromPropertyList: object)
                    == Entry(name: "a", counts: [1, 2], note: nil)
            )
        }
    }

    /// An object that is not a property list, or holds something that is not one, is refused at
    /// the top, as bytes that are not a property list are by `PropertyListDecoder`.
    @Test
    func refusesAnObjectThatIsNotAPropertyList() throws {
        let objects: [Any] = [NSNull(), [1, NSNull()] as [Any], ["a": NSNull()] as [String: Any]]
        let types: [any Decodable.Type] = [[Int].self, [String: Int].self, Int.self]

        for object in objects {
            for type in types {
                let error = try #require(throws: DecodingError.self) {
                    _ = try decoder.decode(type, fromPropertyList: object)
                }

                guard case .dataCorrupted(let context) = error else {
                    Issue.record("\(error) is not dataCorrupted")
                    continue
                }

                #expect(context.codingPath.isEmpty)
            }
        }
    }
    #endif
}

extension PathRecorder {
    /// Creates the record of a path, for a test to compare one against.
    fileprivate init(path: [String]) {
        self.path = path
    }
}
