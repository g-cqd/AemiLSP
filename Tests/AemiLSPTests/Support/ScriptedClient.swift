import AemiJSON
import AemiJSONRPC
import Synchronization

@testable import AemiLSP

/// A client scripted by a test: writes messages to a ``LanguageServer`` running in a task, and reads what it wrote.
final class ScriptedClient: Sendable {
    private let sink = Sink()
    private let feed: AsyncThrowingStream<[UInt8], any Error>.Continuation
    private let run: Task<Int32, Never>
    private let nextID = Mutex(0)

    init(_ server: LanguageServer) {
        let (input, feed) = AsyncThrowingStream<[UInt8], any Error>.makeStream()
        self.feed = feed
        run = Task { [sink] in await server.run(reading: input, writingTo: sink) }
    }

    /// Sends a request and returns its id.
    @discardableResult
    func send(_ method: String, _ params: JSONValue? = nil) throws -> JSONRPCID {
        let id = nextID.withLock { id in
            id += 1
            return id
        }
        feed.yield(
            ContentLengthFraming.frame(try JSONRPC.request(id: .number(Int64(id)), method: method, params: params))
        )
        return .number(Int64(id))
    }

    func notify(_ method: String, _ params: JSONValue? = nil) throws {
        feed.yield(ContentLengthFraming.frame(try JSONRPC.notification(method: method, params: params)))
    }

    /// The answer to request `id`, once written.
    func response(_ id: JSONRPCID) async throws -> Result<JSON, JSONRPCError> {
        try await until { messages in
            messages.lazy
                .compactMap { message -> Result<JSON, JSONRPCError>? in
                    guard case .response(id, let outcome) = message else { return nil }
                    return outcome
                }
                .first
        }
    }

    /// The `index`th notification of `method` the server sent, once written.
    func notification(_ method: String, _ index: Int = 0) async throws -> JSON? {
        try await until { messages in
            let matching = messages.compactMap { message -> JSON? in
                guard case .notification(let notification) = message, notification.method == method else { return nil }
                return notification.params
            }
            return matching.count > index ? .some(matching[index]) : nil
        }
    }

    /// Every message the server wrote so far.
    var messages: [JSONRPCMessage] {
        var framing = ContentLengthFraming()
        let bodies = (try? framing.append(sink.written.withLock { $0 })) ?? []
        return bodies.compactMap { try? JSONRPCMessage(parsing: $0) }
    }

    /// Ends the client's output and returns the server's exit code.
    func finish() async -> Int32 {
        feed.finish()
        return await run.value
    }

    /// The exit code, once the server returned by itself (after `exit`).
    func exitCode() async -> Int32 { await run.value }

    private func until<T>(_ found: ([JSONRPCMessage]) -> T?) async throws -> T {
        let deadline = ContinuousClock.now + .seconds(20)
        while ContinuousClock.now < deadline {
            if let value = found(messages) { return value }
            try await Task.sleep(for: .milliseconds(2))
        }
        throw TimedOut()
    }

    struct TimedOut: Error {}

    /// What the server wrote.
    private final class Sink: JSONRPCSink {
        let written = Mutex<[UInt8]>([])

        func write(_ bytes: [UInt8]) async throws { written.withLock { $0 += bytes } }
    }
}

extension ScriptedClient {
    /// `initialize` offering `encodings`, then `initialized`.
    func start(encodings: [String] = ["utf-16"]) async throws -> JSON {
        let id = try send(
            "initialize",
            [
                "processId": .null, "rootUri": "file:///work",
                "capabilities": ["general": ["positionEncodings": .array(encodings.map { .string($0) })]],
                "clientInfo": ["name": "scripted"]
            ]
        )
        let result = try await response(id).get()
        try notify("initialized", [:])
        return result
    }

    func open(_ uri: String, _ text: String, version: Int64 = 1) throws {
        try notify(
            "textDocument/didOpen",
            [
                "textDocument": [
                    "uri": .string(uri), "languageId": "swift", "version": .int(version), "text": .string(text)
                ]
            ]
        )
    }
}
