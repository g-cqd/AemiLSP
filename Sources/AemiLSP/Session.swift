internal import AemiJSON
internal import AemiJSONRPC
internal import AemiText
internal import Synchronization

/// One client's session: where it is in the lifecycle, its documents, and the routing of its messages. Requests are admitted
/// and notifications handled on the connection's reader, in the order they arrive.
final class Session: Sendable {
    private enum Phase {
        case waiting
        case running(LanguageClient)
        case shutDown(LanguageClient)
    }

    private struct State {
        var phase = Phase.waiting
        var connection: JSONRPCConnection?
        var exited = false
        var exitCode: Int32 = 1
        var onExit: (@Sendable () -> Void)?
    }

    /// The state, in a box the document handler can hold before the session is initialized.
    private final class Box: Sendable {
        let state = Mutex(State())
    }

    private let box = Box()
    private let server: LanguageServer
    private let service: any LanguageService
    let store: DocumentStore
    let events: DocumentEvents

    init(server: LanguageServer, service: any LanguageService, capacity: Int) {
        self.server = server
        self.service = service
        store = DocumentStore(capacity: capacity)
        events = DocumentEvents { [box, service] event in
            let client = box.state.withLock { state -> LanguageClient? in
                switch state.phase {
                    case .running(let client), .shutDown(let client): client
                    case .waiting: nil
                }
            }
            guard let client else { return }
            switch event {
                case .changed(let document): await service.documentChanged(document, client: client)
                case .closed(let uri): await service.documentClosed(uri, client: client)
            }
        }
    }

    func connect(_ connection: JSONRPCConnection) { box.state.withLock { $0.connection = connection } }

    func onExit(_ action: @escaping @Sendable () -> Void) { box.state.withLock { $0.onExit = action } }

    /// Releases the connection, client, and exit callback once the server loop has finished so the
    /// Session <-> JSONRPCConnection <-> LanguageClient cycle is broken cleanly.
    func disconnect() {
        box.state.withLock { state in
            state.connection = nil
            state.onExit = nil
            state.phase = .waiting
        }
    }

    var exitCode: Int32 { box.state.withLock { $0.exitCode } }

    // MARK: Requests

    func admit(_ request: JSONRPCRequest) async -> JSONRPCConnection.RequestWork {
        switch request.method {
            case "initialize": return initialize(request)
            case "shutdown": return shutdown()
            default: break
        }
        let client = box.state.withLock { state -> Result<LanguageClient, JSONRPCError> in
            switch state.phase {
                case .running(let client): .success(client)
                case .waiting:
                    .failure(
                        JSONRPCError(
                            code: LanguageServerError.serverNotInitialized,
                            message: "\(request.method) before initialize"
                        )
                    )
                case .shutDown:
                    .failure(
                        JSONRPCError(code: JSONRPCError.invalidRequest, message: "\(request.method) after shutdown")
                    )
            }
        }
        switch client {
            case .failure(let error): return { .failure(error) }
            case .success(let client):
                let asked = LanguageRequest(method: request.method, params: request.params, documents: store.all)
                return { [service] in
                    do throws(LanguageServerError) {
                        return .success(try await service.respond(to: asked, client: client))
                    } catch {
                        return .failure(error.rpcError)
                    }
                }
        }
    }

    private func initialize(_ request: JSONRPCRequest) -> JSONRPCConnection.RequestWork {
        let client = box.state.withLock { state -> LanguageClient? in
            guard case .waiting = state.phase, let connection = state.connection else { return nil }
            let client = LanguageClient(initialize: request.params, connection: connection, store: store)
            state.phase = .running(client)
            return client
        }
        guard let client else {
            return {
                .failure(JSONRPCError(code: JSONRPCError.invalidRequest, message: "initialize was already received"))
            }
        }
        let result = server.initializeResult(encoding: client.positionEncoding.rawValue)
        return { .success(result) }
    }

    private func shutdown() -> JSONRPCConnection.RequestWork {
        let refusal = box.state.withLock { state -> JSONRPCError? in
            switch state.phase {
                case .running(let client):
                    state.phase = .shutDown(client)
                    return nil
                case .waiting:
                    return JSONRPCError(
                        code: LanguageServerError.serverNotInitialized,
                        message: "shutdown before initialize"
                    )
                case .shutDown:
                    return JSONRPCError(code: JSONRPCError.invalidRequest, message: "shutdown was already received")
            }
        }
        if let refusal { return { .failure(refusal) } }
        return { [events] in
            await events.idle()
            return .success(.null)
        }
    }

    // MARK: Notifications

    func receive(_ notification: JSONRPCNotification) async {
        if notification.method == "exit" {
            exit()
            return
        }
        let client = box.state.withLock { state -> LanguageClient? in
            guard case .running(let client) = state.phase else { return nil }
            return client
        }
        guard let client else { return }
        let params = notification.params
        switch notification.method {
            case "initialized": await service.initialized(client: client)
            case "textDocument/didOpen": open(params, client: client)
            case "textDocument/didChange": change(params)
            case "textDocument/didSave":
                if let uri = params?["textDocument"]["uri"].string.map(DocumentURI.init(rawValue:)),
                    let document = store.document(uri)
                {
                    events.submit(.changed(document), for: uri)
                }
            case "textDocument/didClose":
                guard let uri = params?["textDocument"]["uri"].string.map(DocumentURI.init(rawValue:)) else { return }
                store.close(uri)
                events.submit(.closed(uri), for: uri)
            default:
                // `$/` notifications a server does not know are to be ignored.
                guard !notification.method.hasPrefix("$/") else { return }
                await service.notified(notification, client: client)
        }
    }

    private func open(_ params: JSON?, client: LanguageClient) {
        let item = params?["textDocument"]
        guard let uri = item?["uri"].string, let text = item?["text"].string else { return }
        let document = TextDocument(
            uri: DocumentURI(uri),
            languageID: item?["languageId"].string ?? "",
            version: item?["version"].int ?? 0,
            bytes: Array(text.utf8),
            encoding: client.positionEncoding
        )
        if let evicted = store.open(document) { events.submit(.closed(evicted), for: evicted) }
        events.submit(.changed(document), for: document.uri)
    }

    private func change(_ params: JSON?) {
        guard let params, let uri = params["textDocument"]["uri"].string.map(DocumentURI.init(rawValue:)),
            let changes = try? AemiJSON.JSONDecoder()
                .decode(
                    [TextDocumentContentChangeEvent].self,
                    from: params["contentChanges"]
                )
        else { return }
        let version = params["textDocument"]["version"].int ?? 0
        guard let document = store.change(uri, version: version, changes) else { return }
        events.submit(.changed(document), for: uri)
    }

    private func exit() {
        let action = box.state.withLock { state -> (@Sendable () -> Void)? in
            guard !state.exited else { return nil }
            state.exited = true
            if case .shutDown = state.phase { state.exitCode = 0 }
            return state.onExit
        }
        action?()
    }
}
