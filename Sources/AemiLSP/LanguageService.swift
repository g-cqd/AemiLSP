public import AemiJSON
public import AemiJSONRPC

/// What a tool provides to be a language server. ``LanguageServer`` does the rest of the protocol: the lifecycle
/// (`initialize`, `shutdown`, `exit`, and what is refused around them), the position encoding, the open documents and their
/// changes, cancellation, and the base protocol's framing.
///
/// Every requirement has a default, so a tool implements what it offers: diagnostics through ``documentChanged(_:client:)``,
/// requests through ``respond(to:client:)`` with what it declares in ``capabilities``.
public protocol LanguageService: Sendable {
    /// What the server offers beyond document sync and the position encoding, which the server declares itself: members of
    /// `ServerCapabilities`, such as `"codeActionProvider": true`.
    var capabilities: [String: JSONValue] { get }

    /// The client said it is ready (`initialized`).
    func initialized(client: LanguageClient) async

    /// A document opened, changed or was saved. Called for one document at a time, in order; when changes come faster
    /// than this returns, the ones in between are skipped and it is called again with the latest.
    func documentChanged(_ document: TextDocument, client: LanguageClient) async

    /// A document closed. By default its diagnostics are cleared.
    func documentClosed(_ uri: DocumentURI, client: LanguageClient) async

    /// The answer to a request. By default, and for a method the service does not know, throw
    /// ``LanguageServerError/methodNotFound(_:)``.
    func respond(to request: LanguageRequest, client: LanguageClient) async throws(LanguageServerError) -> JSONValue

    /// A notification the server does not handle itself.
    func notified(_ notification: JSONRPCNotification, client: LanguageClient) async
}

extension LanguageService {
    public var capabilities: [String: JSONValue] { [:] }

    public func initialized(client: LanguageClient) async {}

    public func documentChanged(_ document: TextDocument, client: LanguageClient) async {}

    public func documentClosed(_ uri: DocumentURI, client: LanguageClient) async {
        await client.publishDiagnostics([], for: uri)
    }

    public func respond(to request: LanguageRequest, client: LanguageClient) async throws(LanguageServerError)
        -> JSONValue
    {
        throw .methodNotFound(request.method)
    }

    public func notified(_ notification: JSONRPCNotification, client: LanguageClient) async {}
}

/// A request from the client, with the open documents as they were when it arrived.
public struct LanguageRequest: Sendable {
    public let method: String
    public let params: JSON?
    /// The open documents when the request arrived, by URI.
    public let documents: [DocumentURI: TextDocument]

    public init(method: String, params: JSON?, documents: [DocumentURI: TextDocument]) {
        self.method = method
        self.params = params
        self.documents = documents
    }

    /// The params, decoded; ``LanguageServerError/invalidParams(_:)`` when they do not decode.
    public func decode<Params: Decodable>(_ type: Params.Type) throws(LanguageServerError) -> Params {
        guard let params else { throw .invalidParams("\(method) needs params") }
        do {
            return try AemiJSON.JSONDecoder().decode(type, from: params)
        } catch {
            throw .invalidParams("\(method): \(error)")
        }
    }

    /// The open document the params name in `textDocument.uri`.
    public func document() throws(LanguageServerError) -> TextDocument {
        guard let uri = params?["textDocument"]["uri"].string else {
            throw .invalidParams("\(method) names no document")
        }
        guard let document = documents[DocumentURI(uri)] else { throw .invalidParams("\(uri) is not open") }
        return document
    }
}

/// Why a request was not answered with a result.
public enum LanguageServerError: Error, Sendable, Equatable {
    case methodNotFound(String)
    case invalidParams(String)
    /// The request failed: LSP's `RequestFailed` (-32803).
    case failed(String)
    /// Any other JSON-RPC error.
    case other(JSONRPCError)

    /// The error object the client is sent.
    public var rpcError: JSONRPCError {
        switch self {
            case .methodNotFound(let method):
                JSONRPCError(code: JSONRPCError.methodNotFound, message: "no method \(method)")
            case .invalidParams(let message): JSONRPCError(code: JSONRPCError.invalidParams, message: message)
            case .failed(let message): JSONRPCError(code: Self.requestFailed, message: message)
            case .other(let error): error
        }
    }

    /// LSP's `RequestFailed`.
    public static let requestFailed = -32803
    /// LSP's `ServerNotInitialized`.
    public static let serverNotInitialized = -32002
}
