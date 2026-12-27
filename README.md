# PropertyList

[![GitHub Actions — Swift](https://github.com/sinoru/swift-property-list/actions/workflows/swift.yml/badge.svg)](https://github.com/sinoru/swift-property-list/actions/workflows/swift.yml)
[![GitHub Actions — Apple Platforms](https://github.com/sinoru/swift-property-list/actions/workflows/apple-platforms.yml/badge.svg)](https://github.com/sinoru/swift-property-list/actions/workflows/apple-platforms.yml)

[![Swift Package Index — Swift Versions](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fsinoru%2Fswift-property-list%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/sinoru/swift-property-list)
[![Swift Package Index — Platforms](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fsinoru%2Fswift-property-list%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/sinoru/swift-property-list)

**PropertyList** models a property list as a Swift value: an enum over the shapes the format
holds, and a `Codable` pair that reads and writes one directly. `UserDefaults` and
`PropertyListSerialization` deal in `Any`, so anything looking inside a stored value casts its
way down the tree and gets no help from the compiler on the way. This is that tree with the
casts already made.

## Table of Contents

* [Getting Started](#getting-started)
* [The Value](#the-value)
* [Reading and Writing](#reading-and-writing)
* [Encoding and Decoding](#encoding-and-decoding)
* [Platform Support](#platform-support)
* [Using PropertyList in Your Project](#using-propertylist-in-your-project)
* [Contributing](#contributing)
* [License](#license)

## Getting Started

```swift
import PropertyList

let value = try PropertyListSerialization.propertyListValue(from: data)

let name = value["Profile"]?["name"]?.string
let firstTag = value["Profile"]?["tags"]?[0]?.string
let retries = value["Retries", default: 3].integer
```

`PropertyListValue` is `Hashable` and `Sendable`, builds from literals, and bridges to and
from the `Any` that Foundation deals in. Nothing here traps: a wrong shape and a missing key
both read as `nil`, which is the question a caller walking a tree it did not write is actually
asking.

## The Value

```swift
public enum PropertyListValue: Hashable, Sendable {
    case dictionary([String: PropertyListValue])
    case array([PropertyListValue])
    case string(String)
    case data(Data)
    case date(Date)
    case bool(Bool)
    case integer(Int64)
    case unsignedInteger(UInt64)
    case real(Double)
}
```

Three of the cases are places where the format and Swift disagree, and each is decided in
favour of the format:

* **There is no null.** A property list has no such value, so a `nil` inside one is a
  convention between an encoder and a decoder rather than something the format can carry.
  This package writes Foundation's `$null` sentinel, so a value written by
  `PropertyListEncoder` reads here and one written here reads in `PropertyListDecoder`;
  `isNull` reports whether a stored value stands for a `nil` rather than for itself.
* **`bool` is separate from `integer`.** `<true/>` and `<integer>1</integer>` are different
  values in the format, `defaults(1)` prints them differently, and a reader asking for one
  when the other is stored is asking about the writer's intent — which is only answerable
  while the two are still distinguishable.
* **`unsignedInteger` exists only for what `integer` cannot hold,** which is every value above
  `Int64.max`. Keeping it to that leaves one spelling per number, so two values that are the
  same number are also `==`.

A `Float` widens into `real` rather than taking a case of its own. Every `Float` converts to
`Double` exactly and converts back exactly, so the only difference is four bytes in a binary
property list.

## Reading and Writing

From bytes, in whichever format they are written — binary, XML, or OpenStep:

```swift
let value = try PropertyListSerialization.propertyListValue(from: data)
```

From the `Any` the defaults system hands back, and back to the one it takes:

```swift
guard let object = UserDefaults.standard.object(forKey: "Profile"),
      let value = PropertyListValue(propertyList: object) else { return }

UserDefaults.standard.set(value.propertyList, forKey: "Profile")
```

Reading bytes goes through `PropertyListSerialization.propertyListValue(from:)` rather than
through `Decodable`, and the reason is fidelity. `<real>2.0</real>` and `<integer>2</integer>`
are different documents, and `propertyListValue(from:)` keeps them apart by asking
`CFNumberIsFloatType`. A `Decoder` has no such question to ask — it says what a value can be
read *as*, never what it was written *as* — so reading the same bytes through `Decodable`
yields `integer` for both, and writing that tree back out has changed the document.

Bytes with a type to read them into want `PropertyListDecoder` and no tree in between;
`propertyListValue(from:)` is for bytes whose shape the caller does not know in advance.

Each case has an accessor that answers `nil` for every other case — `dictionary`, `array`,
`string`, `data`, `date`, `bool`, `integer`, `unsignedInteger`, `real`. Assigning through a key
creates the dictionary if there is not one, and assigning `nil` removes the key, since absence
is the only thing a property list dictionary can say about a value it does not hold.
Subscripting by index is read-only and bounds-checked: there is no position for an assignment
to create the way a key creates itself.

```swift
var profile: PropertyListValue = [
    "name": "Jane Doe",
    "age": 30,
    "tags": ["swift", "macOS"],
    "enabled": true,
]

profile["nickname"] = "Janie"
profile["age"] = nil
```

## Encoding and Decoding

`PropertyListValueEncoder` and `PropertyListValueDecoder` read and write a `PropertyListValue`
tree directly, without serializing it to `Data` and scanning it back:

```swift
let value = try PropertyListValueEncoder().encode(profile)
let decoded = try PropertyListValueDecoder().decode(Profile.self, from: value)
```

With the object the defaults system hands back, decode from the object rather than from a tree
made of it:

```swift
guard let object = UserDefaults.standard.object(forKey: "Profile") else { return }

let profile = try PropertyListValueDecoder().decode(Profile.self, fromPropertyList: object)
```

It decodes what `decode(_:from:)` decodes from `PropertyListValue(propertyList:)` of the same
object, and does not always make the tree to do it. On Apple platforms an array, or a
dictionary keyed by `String`, of `String`, `Int`, `Double`, `Bool`, `Date` or `Data` is read
from the object into the collection asked for: a stored `[Date]` of a hundred in about a third
of the instructions `object as? [Date]` takes, and a `[String: Date]` in about two thirds.

Numbers convert across integer and real at every depth, because a property list keeps no
`Float`/`Double`/`Int` distinction to hold a decoder to. Neither side has a top-level fragment
restriction: a single `String` encodes as a `PropertyListValue` on its own, with no
single-element array to get past.

`PropertyListValue` is itself `Codable`, so it can sit inside any other `Codable` type as a
field whose shape is not known in advance.

## Platform Support

The package supports macOS 12, Mac Catalyst 15, iOS 15, tvOS 15, watchOS 8, and visionOS 1 or
later, along with every platform Foundation builds for. Away from Apple platforms the bridge to
Foundation's `Any` sits behind a trait of its own — see
[Using PropertyList in Your Project](#using-propertylist-in-your-project). Two other things
differ, and neither in what is read. One is the read with no tree between the object and the
collection, described in [Encoding and Decoding](#encoding-and-decoding), which Apple platforms
alone have. The other is how a number arriving as an `Any` is told apart. Darwin hands every
number back as an `NSNumber`, booleans included, so the CoreFoundation type ID is what separates
`bool` from a number, and `CFNumberIsFloatType` what separates `real` from `integer`.
swift-corelibs-foundation hands a number back as an `NSNumber` from `PropertyListSerialization`
and as a Swift number from `UserDefaults`, a Boolean as a Swift `Bool` from both, and keeps
CoreFoundation out of reach. So either is bridged to an `NSNumber` and asked for its `objCType`,
which separates `real` from `integer`, and whether it is one of the two Boolean singletons, which
separates `bool` from both.

Building the package requires Swift 6.3 or later.

### Running the tests

`swift test` needs no arguments and takes no environment variables. Away from Apple platforms a
plain run leaves out the tests of the bridge to Foundation's `Any`, as it leaves out the bridge
itself; asking for its trait runs them as well:

```sh
swift test --traits ValueCoder,ValueFoundation
```

### Running the benchmarks

The measurements are a package of their own, under `Benchmarks`, so that the harness they run on
— [Benchmark](https://github.com/ordo-one/benchmark) — is never among what a
consumer of this one resolves. They hold this package's coder against the `Data` round trip it
replaced, and the ways to a `PropertyListValue` against each other. No documentation above quotes
those and no API here was chosen on them.

They also read a stored value into a Swift type for each kind of value a property list holds: an
array and a dictionary of every leaf, two of the arrays at a tenth and at ten times the size,
collections of collections, and the values an encoder made a property list out of. A value is
read by a cast, which is what Foundation's own bridging costs for the same object, and by the
coder — as a whole, and as the walk and the decoding it is made of, so that a change to either
half shows where it was made. Two kinds of value are read fewer ways: one that was encoded has no
cast beside it, since no cast reads one, and the arrays of another size are read whole and by a
cast alone. On Linux the whole read and the walk are each measured twice, over what
`PropertyListSerialization` hands back and over what `UserDefaults` does, which are not the same
objects there. These are the numbers [Encoding and Decoding](#encoding-and-decoding) quotes.

```sh
cd Benchmarks
swift package benchmark
```

Read the numbers; nothing there fails on a regression, because a number means something next to
the number beside it, or next to a baseline from the same machine, rather than next to one from
another machine. A baseline is how a change is held against what came before it: record one,
make the change, and compare.

```sh
swift package --allow-writing-to-package-directory benchmark baseline update before
swift package benchmark baseline compare before
```

## Using PropertyList in Your Project

To use this package in a SwiftPM project, add the following to your `Package.swift`:

```swift
dependencies: [
    .package(
        url: "https://github.com/sinoru/swift-property-list.git",
        from: "1.1.0"
    ),
]
```

Then add `PropertyList` as a dependency of your target:

```swift
.target(
    name: "MyTarget",
    dependencies: [
        .product(name: "PropertyList", package: "swift-property-list"),
    ]
),
```

The value and the coder each live behind a
[package trait](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0450-swiftpm-package-traits.md)
of the same name, both enabled by default. A consumer that only reads a property list can
leave the coder out:

```swift
.package(
    url: "https://github.com/sinoru/swift-property-list.git",
    from: "1.1.0",
    traits: ["Value"]
),
```

`Value` provides `PropertyListValue` and its accessors. `ValueCoder` provides
`PropertyListValueEncoder` and `PropertyListValueDecoder`, and enables `Value` with it, since
both coders read and write that type. The split is by size: the value and its accessors are a
few hundred lines, and the coder pair is several times that.

`ValueFoundation` provides the bridge to Foundation's `Any` —
`PropertyListValue(propertyList:)`, `propertyList`,
`PropertyListSerialization.propertyListValue(from:)`, and with `ValueCoder`
`PropertyListValueDecoder.decode(_:fromPropertyList:)` — and enables `Value` with it. It only
matters away from Apple platforms, where everything else reads `Data` and `Date` from
FoundationEssentials and this is the one part that needs Foundation itself, and the ICU that
comes with it. It is off by default there; on Apple platforms Foundation is part of the system
and the bridge is always available. A consumer on Linux that wants it asks for it alongside the
defaults:

```swift
.package(
    url: "https://github.com/sinoru/swift-property-list.git",
    from: "1.1.0",
    traits: [.defaults, "ValueFoundation"]
),
```

Without it, bytes are read through `PropertyListDecoder`, which FoundationEssentials provides —
at the cost of the fidelity described in [Reading and Writing](#reading-and-writing):

```swift
let value = try PropertyListDecoder().decode(PropertyListValue.self, from: data)
```

## Contributing

Bug reports, feature ideas, and pull requests are welcome on
[GitHub](https://github.com/sinoru/swift-property-list).

## License

[Apache License 2.0](LICENSE)
