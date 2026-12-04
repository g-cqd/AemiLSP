/// A place in a text document, as LSP counts it: a 0-based line, and a 0-based column in the code units the server and
/// client agreed on at `initialize` (``LanguageClient/positionEncoding``; UTF-16 unless they agreed otherwise).
public struct Position: Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    public var line: Int
    public var character: Int

    public init(line: Int, character: Int) {
        self.line = line
        self.character = character
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.line, lhs.character) < (rhs.line, rhs.character)
    }

    public var description: String { "\(line):\(character)" }
}

/// From `start` up to, not including, `end`.
public struct Range: Sendable, Hashable, Codable, CustomStringConvertible {
    public var start: Position
    public var end: Position

    public init(start: Position, end: Position) {
        self.start = start
        self.end = end
    }

    /// The empty range at `position`.
    public init(at position: Position) { self.init(start: position, end: position) }

    /// Whether `position` is in the range; an empty range holds the position it is at, as a cursor does.
    public func contains(_ position: Position) -> Bool {
        start == end ? position == start : start <= position && position < end
    }

    public var description: String { "\(start)-\(end)" }
}

/// A range in a document.
public struct Location: Sendable, Hashable, Codable {
    public var uri: DocumentURI
    public var range: Range

    public init(uri: DocumentURI, range: Range) {
        self.uri = uri
        self.range = range
    }
}

/// A replacement of a range's text.
public struct TextEdit: Sendable, Hashable, Codable {
    // @dl:accept -- LSP's two-member records (TextEdit, MarkupContent) share the shape of a memberwise init
    public var range: Range
    public var newText: String

    public init(range: Range, newText: String) {
        self.range = range
        self.newText = newText
    }
}

/// Edits to documents, by document.
public struct WorkspaceEdit: Sendable, Hashable, Codable {
    public var changes: [DocumentURI: [TextEdit]]

    public init(changes: [DocumentURI: [TextEdit]]) { self.changes = changes }

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    private enum CodingKeys: String, CodingKey { case changes }

    // A dictionary keyed by a type that is not `String` would be coded as an array of pairs: LSP wants an object.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let byURI = try container.nestedContainer(keyedBy: Key.self, forKey: .changes)
        var changes: [DocumentURI: [TextEdit]] = [:]
        for key in byURI.allKeys {
            changes[DocumentURI(key.stringValue)] = try byURI.decode([TextEdit].self, forKey: key)
        }
        self.changes = changes
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        var byURI = container.nestedContainer(keyedBy: Key.self, forKey: .changes)
        for (uri, edits) in changes.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            try byURI.encode(edits, forKey: Key(stringValue: uri.rawValue))
        }
    }
}

/// How important a message is: `window/showMessage`, `window/logMessage`.
public enum MessageType: Int, Sendable, Hashable, Codable {
    case error = 1
    case warning = 2
    case info = 3
    case log = 4
    case debug = 5
}

/// Text for a person, plain or Markdown.
public struct MarkupContent: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Hashable, Codable {
        case plaintext
        case markdown
    }

    public var kind: Kind
    public var value: String

    public init(kind: Kind, value: String) {
        self.kind = kind
        self.value = value
    }
}

/// The answer to `textDocument/hover`.
public struct Hover: Sendable, Hashable, Codable {
    public var contents: MarkupContent
    public var range: Range?

    public init(contents: MarkupContent, range: Range? = nil) {
        self.contents = contents
        self.range = range
    }
}
