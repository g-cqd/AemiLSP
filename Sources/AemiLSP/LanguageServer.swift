internal import AemiIO
internal import AemiJSON
public import AemiJSONRPC
internal import AemiRuntime
internal import OrderedCollections
internal import Synchronization

/// A language server: the Language Server Protocol's base protocol and lifecycle around a ``LanguageService``.
///
/// - **Framing**: `Content-Length` headers, bounded (8 KiB of headers, 64 MiB a message).
/// - **Lifecycle**: requests before `initialize` are refused with `ServerNotInitialized`, notifications dropped; a second
///   `initialize` and any request after `shutdown` are invalid. `exit` ends the session: ``run(reading:writingTo:)`` returns 0
///   after a `shutdown`, 1 without one, as LSP asks a server's process to exit.
/// - **Position encoding**: UTF-8 when the client offers it, else UTF-16; ``TextDocument`` converts.
/// - **Documents**: `didOpen`, incremental and full `didChange`, `didSave`, `didClose` keep the open documents; a request is
///   given them as they were when it arrived. The service hears of each change in order, the ones it is too slow for
///   skipped (``LanguageService/documentChanged(_:client:)``).
/// - **Concurrency**: requests run concurrently; `$/cancelRequest` cancels one's task and answers it `RequestCancelled`.
public final class LanguageServer: Sendable {
    public let name: String
    public let version: String
    private let service: any LanguageService
    private let maximumOpenDocuments: Int

    public init(name: String, version: String, service: some LanguageService, maximumOpenDocuments: Int = 1024) {
        self.name = name
        self.version = version
        self.service = service
        self.maximumOpenDocuments = maximumOpenDocuments
    }

    /// Serves the client whose messages are `chunks`, writing to `sink`, until `exit` or the end of `chunks`, and returns the
    /// exit code LSP asks for: 0 after `shutdown` then `exit`, else 1.
    public func run(reading chunks: some AsyncSequence<[UInt8], any Error> & Sendable, writingTo sink: any JSONRPCSink)
        async
        -> Int32
    {
        let session = Session(server: self, service: service, capacity: maximumOpenDocuments)
        let connection = JSONRPCConnection(
            serving: sink,
            framing: .contentLength,
            cancellation: .languageServer,
            admit: { request in await session.admit(request) },
            onNotification: { notification in await session.receive(notification) }
        )
        session.connect(connection)
        let (input, feed) = AsyncThrowingStream<[UInt8], any Error>.makeStream()
        session.onExit { feed.finish() }
        let reader = Task {
            do {
                for try await chunk in chunks { feed.yield(chunk) }
                feed.finish()
            } catch {
                feed.finish(throwing: error)
            }
        }
        await connection.run(reading: input)
        reader.cancel()
        await session.events.idle()
        let code = session.exitCode
        session.disconnect()
        return code
    }

    /// Serves the client on standard input and output, as an editor runs a server; returns the exit code.
    public func runStandardStreams() async -> Int32 {
        DescriptorWriter.ignoreBrokenPipeSignal()
        let pool = BlockingOffloadPool(width: 1)
        let code = await run(
            reading: FileDescriptorChunks(descriptor: 0, pool: pool),
            writingTo: DescriptorWriter.standardOutput
        )
        // Do not call pool.shutdown() while a reader thread may still be blocked inside read(0, ...)
        // after an exit notification or framing error before stdin closes; process exit tears it down.
        return code
    }

    /// The `initialize` result.
    func initializeResult(encoding: String) -> JSONValue {
        var capabilities: [String: JSONValue] = [
            "positionEncoding": .string(encoding),
            "textDocumentSync": ["openClose": true, "change": 2, "save": ["includeText": false]]
        ]
        for (key, value) in service.capabilities { capabilities[key] = value }
        let sorted = capabilities.sorted { $0.key < $1.key }
        return [
            "capabilities": .object(.init(uniqueKeysWithValues: sorted)),
            "serverInfo": ["name": .string(name), "version": .string(version)]
        ]
    }
}
