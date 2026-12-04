public import AemiText

/// An open document as the client last described it: its bytes, its lines, and the code units its positions count in.
/// A value: a request is given the documents as they were when it arrived, whatever changes come after.
public struct TextDocument: Sendable {
    public let uri: DocumentURI
    public let languageID: String
    /// The client's version, which rises with each change.
    public let version: Int
    /// The text, as UTF-8.
    public let bytes: [UInt8]
    /// Where its lines start; lines end at LF, CRLF and a lone CR, as LSP ends them.
    public let lines: LineIndex
    /// What a ``Position``'s column counts.
    public let encoding: LineIndex.CodeUnits

    public init(uri: DocumentURI, languageID: String, version: Int, bytes: [UInt8], encoding: LineIndex.CodeUnits) {
        self.uri = uri
        self.languageID = languageID
        self.version = version
        self.bytes = bytes
        self.encoding = encoding
        lines = LineIndex(bytes, breaks: .lineFeedOrReturn)
    }

    /// The text, decoded: an invalid byte reads as U+FFFD.
    public var text: String { String(decoding: bytes, as: UTF8.self) }

    /// The byte offset of `position`. A line past the last is the end of the text, and a column past a line's end is the
    /// end of the line, as LSP asks.
    public func offset(of position: Position) -> Int {
        guard position.line >= 0 else { return 0 }
        return lines.offset(of: .init(line: position.line, character: position.character), in: encoding)
            ?? bytes.count
    }

    /// The position of the byte at `offset`, clamped into the text.
    public func position(of offset: Int) -> Position {
        let position = lines.position(of: offset, in: encoding)
        return Position(line: position.line, character: position.character)
    }

    /// The position of a 1-based line and 1-based UTF-8 column, as compilers and syntax trees report them; nil when there
    /// is no such line.
    public func position(line: Int, utf8Column column: Int) -> Position? {
        guard line >= 1, line <= lines.lineCount else { return nil }
        let start = lines.start(ofLine: line - 1)
        let end = lines.end(ofLine: line - 1)
        return position(of: min(start + max(column - 1, 0), end))
    }

    /// The range of bytes `range` covers, its ends in order.
    public func byteRange(of range: Range) -> Swift.Range<Int> {
        let start = offset(of: range.start)
        let end = offset(of: range.end)
        return min(start, end) ..< max(start, end)
    }

    /// The document after `changes`, in order, at `version`: a change without a range replaces the whole text.
    public func applying(_ changes: [TextDocumentContentChangeEvent], version: Int) -> Self {
        var document = Self(
            uri: uri,
            languageID: languageID,
            version: version,
            lines: lines,
            bytes: bytes,
            encoding: encoding
        )
        for change in changes {
            var bytes = document.bytes
            if let range = change.range {
                bytes.replaceSubrange(document.byteRange(of: range), with: change.text.utf8)
            } else {
                bytes = Array(change.text.utf8)
            }
            document = Self(uri: uri, languageID: languageID, version: version, bytes: bytes, encoding: encoding)
        }
        return document
    }

    private init(
        uri: DocumentURI,
        languageID: String,
        version: Int,
        lines: LineIndex,
        bytes: [UInt8],
        encoding: LineIndex.CodeUnits
    ) {
        self.uri = uri
        self.languageID = languageID
        self.version = version
        self.lines = lines
        self.bytes = bytes
        self.encoding = encoding
    }
}

/// One change of `textDocument/didChange`: the range it replaces and its new text, or the whole text when it has no range.
public struct TextDocumentContentChangeEvent: Sendable, Hashable, Codable {
    public var range: Range?
    public var text: String

    public init(range: Range? = nil, text: String) {
        self.range = range
        self.text = text
    }
}
