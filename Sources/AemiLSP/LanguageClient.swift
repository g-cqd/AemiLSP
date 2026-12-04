public import AemiJSON
internal import AemiJSONRPC
public import AemiText

/// The client a ``LanguageServer`` serves, as a service sees it: what it said at `initialize`, and what can be sent to it.
public final class LanguageClient: Sendable {
    /// What the client's `clientInfo` named it, when it did.
    public let name: String?
    /// The column units the server and client agreed on: UTF-8 when the client offers it, else UTF-16, LSP's default.
    public let positionEncoding: LineIndex.CodeUnits
    /// The client's `capabilities`.
    public let capabilities: JSONValue
    /// The workspace folders' URIs, or the root URI of a client that has no folders.
    public let workspaceFolders: [DocumentURI]
    /// The client's `initializationOptions`, when it sent some.
    public let initializationOptions: JSONValue?

    private let connection: JSONRPCConnection
    private let store: DocumentStore

    init(initialize params: JSON?, connection: JSONRPCConnection, store: DocumentStore) {
        self.connection = connection
        self.store = store
        name = params?["clientInfo"]["name"].string
        let offered = params?["capabilities"]["general"]["positionEncodings"].array?.compactMap(\.string) ?? []
        positionEncoding = offered.contains(LineIndex.CodeUnits.utf8.rawValue) ? .utf8 : .utf16
        capabilities = params.map { JSONValue($0["capabilities"]) } ?? .object([:])
        let folders = params?["workspaceFolders"].array?.compactMap { $0["uri"].string } ?? []
        if !folders.isEmpty {
            workspaceFolders = folders.map(DocumentURI.init(rawValue:))
        } else if let root = params?["rootUri"].string {
            workspaceFolders = [DocumentURI(root)]
        } else {
            workspaceFolders = []
        }
        let options = params?["initializationOptions"]
        initializationOptions = options.flatMap { $0.exists ? JSONValue($0) : nil }
    }

    /// The open document at `uri` as it is now, if it is open.
    public func document(_ uri: DocumentURI) -> TextDocument? { store.document(uri) }

    /// Replaces the diagnostics shown for `uri`: an empty list clears them. `version` is the document's, when they are of
    /// one; a client may drop diagnostics of a version older than its own.
    public func publishDiagnostics(_ diagnostics: [Diagnostic], for uri: DocumentURI, version: Int? = nil) async {
        struct Params: Encodable {
            let uri: DocumentURI
            let version: Int?
            let diagnostics: [Diagnostic]
        }
        await notify(
            "textDocument/publishDiagnostics",
            encoding: Params(uri: uri, version: version, diagnostics: diagnostics)
        )
    }

    /// Writes `message` to the client's log (`window/logMessage`).
    public func log(_ message: String, type: MessageType = .log) async {
        await notify("window/logMessage", ["type": .int(Int64(type.rawValue)), "message": .string(message)])
    }

    /// Shows `message` to the person (`window/showMessage`).
    public func show(_ message: String, type: MessageType = .info) async {
        await notify("window/showMessage", ["type": .int(Int64(type.rawValue)), "message": .string(message)])
    }

    /// Sends a notification; one the client cannot be sent (it has gone) is dropped.
    public func notify(_ method: String, _ params: JSONValue? = nil) async {
        try? await connection.notify(method, params)
    }

    /// Sends a notification whose params are `params`, encoded.
    public func notify(_ method: String, encoding params: some Encodable) async {
        guard let value = try? Self.jsonValue(params) else { return }
        await notify(method, value)
    }

    /// Sends a request to the client, such as `workspace/applyEdit` or `workspace/configuration`, and returns its result.
    public func request(_ method: String, _ params: JSONValue? = nil, timeout: Duration = .seconds(120)) async throws
        -> JSON
    {
        try await connection.request(method, params, timeout: timeout)
    }

    /// `value` as JSON: what a service returns from ``LanguageService/respond(to:client:)`` for a `Codable` answer.
    public static func jsonValue(_ value: some Encodable) throws -> JSONValue {
        JSONValue(try AemiJSON.parse(AemiJSON.JSONEncoder().encodeToBytes(value)).root)
    }
}
