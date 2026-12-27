//
//  Theme.swift
//  PropertyListBenchmarks
//

/// A value an encoder stores as the string it is backed by, and a decoder has to read back.
///
/// The smallest thing that is encoded rather than stored as it is: a scalar in the property list,
/// and a type that decodes itself on the way out.
enum Theme: String, Codable, Sendable {
    /// The light appearance.
    case light
    /// The dark appearance.
    case dark
}
