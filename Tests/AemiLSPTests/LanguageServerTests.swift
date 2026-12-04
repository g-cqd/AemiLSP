import AemiJSON
import AemiJSONRPC
import AemiText
import Synchronization
import Testing

@testable import AemiLSP

/// A service that reports each document's lines holding `TODO`, answers hover with the document's version, and has one slow
/// request for cancellation.
private struct TodoService: LanguageService {
    var capabilities: [String: JSONValue] { ["hoverProvider": true] }

    func documentChanged(_ document: TextDocument, client: LanguageClient) async {
        var diagnostics: [Diagnostic] = []
        for line in 0 ..< document.lines.lineCount
        where document.lines.content(ofLine: line).starts(with: Array("TODO".utf8)) {
            let start = Position(line: line, character: 0)
            diagnostics.append(Diagnostic(range: Range(at: start), severity: .warning, source: "todo", message: "TODO"))
        }
        await client.publishDiagnostics(diagnostics, for: document.uri, version: document.version)
    }

    func respond(to request: LanguageRequest, client: LanguageClient) async throws(LanguageServerError) -> JSONValue {
        switch request.method {
            case "textDocument/hover":
                let document = try request.document()
                let asked = try request.decode(TextDocumentPositionParams.self)
                let offset = document.offset(of: asked.position)
                return ["contents": ["kind": "plaintext", "value": .string("v\(document.version) @\(offset)")]]
            case "slow":
                try? await Task.sleep(for: .seconds(60))
                return "ran out"
            default:
                throw .methodNotFound(request.method)
        }
    }
}

@Suite(.timeLimit(.minutes(1))) struct LanguageServerTests {
    private func server(_ service: some LanguageService = TodoService()) -> LanguageServer {
        LanguageServer(name: "test", version: "1.0", service: service)
    }

    @Test func `the lifecycle: nothing before initialize, nothing after shutdown, exit 0 after shutdown`() async throws
    {
        let client = ScriptedClient(server())
        let early = try client.send("textDocument/hover", [:])
        #expect(try await client.response(early).failure?.code == LanguageServerError.serverNotInitialized)
        let earlyShutdown = try client.send("shutdown")
        #expect(try await client.response(earlyShutdown).failure?.code == LanguageServerError.serverNotInitialized)
        let result = try await client.start()
        #expect(result["capabilities"]["positionEncoding"].string == "utf-16")
        #expect(result["capabilities"]["hoverProvider"].bool == true)
        #expect(result["capabilities"]["textDocumentSync"]["change"].int == 2)
        #expect(result["serverInfo"]["name"].string == "test")
        let again = try client.send("initialize", [:])
        #expect(try await client.response(again).failure?.code == JSONRPCError.invalidRequest)
        let unknown = try client.send("workspace/unknown", [:])
        #expect(try await client.response(unknown).failure?.code == JSONRPCError.methodNotFound)
        let shutdown = try client.send("shutdown")
        #expect(try await client.response(shutdown).success?.isNull == true)
        let late = try client.send("textDocument/hover", [:])
        #expect(try await client.response(late).failure?.code == JSONRPCError.invalidRequest)
        let twice = try client.send("shutdown")
        #expect(try await client.response(twice).failure?.code == JSONRPCError.invalidRequest)
        try client.notify("exit")
        #expect(await client.exitCode() == 0)
    }

    @Test func `exit without shutdown is exit code 1, and so is a client that goes`() async throws {
        let exiting = ScriptedClient(server())
        _ = try await exiting.start()
        try exiting.notify("exit")
        #expect(await exiting.exitCode() == 1)
        let leaving = ScriptedClient(server())
        _ = try await leaving.start()
        #expect(await leaving.finish() == 1)
    }

    @Test func `UTF-8 when the client offers it`() async throws {
        let client = ScriptedClient(server())
        let result = try await client.start(encodings: ["utf-32", "utf-8", "utf-16"])
        #expect(result["capabilities"]["positionEncoding"].string == "utf-8")
        _ = await client.finish()
    }

    @Test func `documents: open, incremental changes in UTF-16, diagnostics, close clears them`() async throws {
        let service = TodoService()
        let client = ScriptedClient(server(service))
        _ = try await client.start()
        try client.open("file:///a.swift", "let 😀 = 1\nTODO one\n")
        let first = try #require(try await client.notification("textDocument/publishDiagnostics"))
        #expect(first["diagnostics"].array?.count == 1 && first["version"].int == 1)
        // Replace `1` (UTF-16 column 9, after the surrogate pair) by `2`, and add a TODO line.
        try client.notify(
            "textDocument/didChange",
            [
                "textDocument": ["uri": "file:///a.swift", "version": 2],
                "contentChanges": [
                    ["range": ["start": ["line": 0, "character": 9], "end": ["line": 0, "character": 10]], "text": "2"],
                    [
                        "range": ["start": ["line": 2, "character": 0], "end": ["line": 2, "character": 0]],
                        "text": "TODO two\n"
                    ]
                ]
            ]
        )
        let hovered = try client.send(
            "textDocument/hover",
            ["textDocument": ["uri": "file:///a.swift"], "position": ["line": 0, "character": 9]]
        )
        // Byte 11: "let " is 4 bytes, the emoji 4, " = " 3.
        #expect(try await client.response(hovered).success?["contents"]["value"].string == "v2 @11")
        let second = try #require(try await client.notification("textDocument/publishDiagnostics", 1))
        #expect(second["diagnostics"].array?.count == 2 && second["version"].int == 2)
        try client.notify("textDocument/didClose", ["textDocument": ["uri": "file:///a.swift"]])
        let cleared = try #require(try await client.notification("textDocument/publishDiagnostics", 2))
        #expect(cleared["diagnostics"].array?.isEmpty == true)
        let gone = try client.send(
            "textDocument/hover",
            ["textDocument": ["uri": "file:///a.swift"], "position": ["line": 0, "character": 0]]
        )
        #expect(try await client.response(gone).failure?.code == JSONRPCError.invalidParams)
        _ = await client.finish()
    }

    @Test func `a cancelled request is answered RequestCancelled`() async throws {
        let client = ScriptedClient(server())
        _ = try await client.start()
        let slow = try client.send("slow")
        try client.notify("$/cancelRequest", ["id": slow.jsonValue])
        #expect(try await client.response(slow).failure?.code == JSONRPCError.requestCancelled)
        _ = await client.finish()
    }
}

extension Result {
    var success: Success? { try? get() }

    var failure: Failure? {
        guard case .failure(let error) = self else { return nil }
        return error
    }
}
