/// A finding in a document, as `textDocument/publishDiagnostics` carries it.
public struct Diagnostic: Sendable, Hashable, Codable {
    public enum Severity: Int, Sendable, Hashable, Codable {
        case error = 1
        case warning = 2
        case information = 3
        case hint = 4
    }

    public enum Tag: Int, Sendable, Hashable, Codable {
        /// Code that is not used: clients fade it.
        case unnecessary = 1
        /// Code that is deprecated: clients strike it through.
        case deprecated = 2
    }

    /// Another place a diagnostic points to, with why.
    public struct RelatedInformation: Sendable, Hashable, Codable {
        public var location: Location
        public var message: String

        public init(location: Location, message: String) {
            self.location = location
            self.message = message
        }
    }

    public var range: Range
    public var severity: Severity?
    /// The rule or error code, written as a string.
    public var code: String?
    /// The tool that found it.
    public var source: String?
    public var message: String
    public var tags: [Tag]?
    public var relatedInformation: [RelatedInformation]?

    public init(
        range: Range,
        severity: Severity? = nil,
        code: String? = nil,
        source: String? = nil,
        message: String,
        tags: [Tag]? = nil,
        relatedInformation: [RelatedInformation]? = nil
    ) {
        self.range = range
        self.severity = severity
        self.code = code
        self.source = source
        self.message = message
        self.tags = tags
        self.relatedInformation = relatedInformation
    }
}

/// A change a client can offer: a quick fix, a refactoring.
public struct CodeAction: Sendable, Hashable, Codable {
    public var title: String
    /// `quickfix`, `refactor`, `source`…
    public var kind: String?
    public var diagnostics: [Diagnostic]?
    public var isPreferred: Bool?
    public var edit: WorkspaceEdit?

    public init(
        title: String,
        kind: String? = "quickfix",
        diagnostics: [Diagnostic]? = nil,
        isPreferred: Bool? = nil,
        edit: WorkspaceEdit? = nil
    ) {
        self.title = title
        self.kind = kind
        self.diagnostics = diagnostics
        self.isPreferred = isPreferred
        self.edit = edit
    }
}

/// The params of `textDocument/codeAction`.
public struct CodeActionParams: Sendable, Hashable, Codable {
    public struct Context: Sendable, Hashable, Codable {
        public var diagnostics: [Diagnostic]
        public var only: [String]?
    }

    public var textDocument: TextDocumentIdentifier
    public var range: Range
    /// The diagnostics at the range; LSP requires it, a lenient server reads a request without it.
    public var context: Context?
}

/// A document named by its URI.
public struct TextDocumentIdentifier: Sendable, Hashable, Codable {
    public var uri: DocumentURI

    public init(uri: DocumentURI) { self.uri = uri }
}

/// The params of the requests about a place in a document: hover, definition, references…
public struct TextDocumentPositionParams: Sendable, Hashable, Codable {
    public var textDocument: TextDocumentIdentifier
    public var position: Position
}
