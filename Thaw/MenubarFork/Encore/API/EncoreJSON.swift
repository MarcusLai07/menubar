//
//  EncoreJSON.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation

/// A read-only view over a parsed EncoreJSON value, for walking YouTube's deeply
/// nested responses without a cast at every step. A missing key or index
/// gives `.null` rather than crashing, so a renderer YouTube renames just
/// turns into an empty result.
nonisolated struct EncoreJSON: @unchecked Sendable {
    let value: Any?

    static let null = EncoreJSON(nil)

    init(_ value: Any?) {
        self.value = value is NSNull ? nil : value
    }

    init(data: Data) throws {
        self.init(try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
    }

    subscript(key: String) -> EncoreJSON {
        EncoreJSON((value as? [String: Any])?[key])
    }

    subscript(index: Int) -> EncoreJSON {
        guard let array = value as? [Any], array.indices.contains(index) else { return .null }
        return EncoreJSON(array[index])
    }

    /// Follows a dotted path such as `"contents.singleColumnBrowseResultsRenderer.tabs.0"`.
    func at(_ path: String) -> EncoreJSON {
        path.split(separator: ".").reduce(self) { node, part in
            if let index = Int(part) { return node[index] }
            return node[String(part)]
        }
    }

    var exists: Bool { value != nil }
    var string: String? { value as? String }
    var int: Int? { (value as? NSNumber)?.intValue ?? (value as? String).flatMap { Int($0) } }
    var double: Double? { (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap { Double($0) } }
    var bool: Bool? { (value as? NSNumber)?.boolValue }
    var array: [EncoreJSON] { (value as? [Any])?.map(EncoreJSON.init) ?? [] }
    var dictionary: [String: EncoreJSON] { (value as? [String: Any])?.mapValues(EncoreJSON.init) ?? [:] }
    var keys: [String] { (value as? [String: Any]).map { Array($0.keys) } ?? [] }

    /// The first key of an object, which in YouTube's responses names the renderer.
    var rendererName: String? { keys.first { $0.hasSuffix("Renderer") || $0.hasSuffix("ViewModel") } }

    /// Text from either `{"runs":[{"text":…}]}` or `{"simpleText":…}` or `{"content":…}`.
    var text: String? {
        if let simple = self["simpleText"].string { return simple }
        if let content = self["content"].string { return content }
        let runs = self["runs"].array.compactMap { $0["text"].string }
        return runs.isEmpty ? nil : runs.joined()
    }

    /// The text runs, each with its own navigation endpoint (artist and album links).
    var runs: [EncoreJSON] { self["runs"].array }

    /// Serialised back to a compact EncoreJSON string, for handing an endpoint to the page.
    var jsonString: String? {
        guard let value, JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.withoutEscapingSlashes])
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Depth-first search for the first object stored under `key`, for the
    /// few values YouTube moves around between response versions.
    func first(_ key: String, maxDepth: Int = 12) -> EncoreJSON {
        guard maxDepth > 0 else { return .null }
        if let dict = value as? [String: Any] {
            if let hit = dict[key] { return EncoreJSON(hit) }
            for child in dict.values {
                let found = EncoreJSON(child).first(key, maxDepth: maxDepth - 1)
                if found.exists { return found }
            }
        } else if let array = value as? [Any] {
            for child in array {
                let found = EncoreJSON(child).first(key, maxDepth: maxDepth - 1)
                if found.exists { return found }
            }
        }
        return .null
    }
}
