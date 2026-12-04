import AemiText
import Synchronization
import Testing

@testable import AemiLSP

struct DocumentTests {
    @Test func `file URIs to paths and back, percent-encoded as UTF-8`() {
        let uri = DocumentURI(filePath: "/home/a b/é#1.swift")
        #expect(uri.rawValue == "file:///home/a%20b/%C3%A9%231.swift")
        #expect(uri.filePath == "/home/a b/é#1.swift")
        #expect(DocumentURI("file://localhost/tmp/x.swift").filePath == "/tmp/x.swift")
        #expect(DocumentURI("FILE:///tmp/x.swift?query#fragment").filePath == "/tmp/x.swift")
        #expect(DocumentURI("untitled:Untitled-1").filePath == nil)
        #expect(DocumentURI("file://server/share/x").filePath == nil)
        #expect(DocumentURI("file:///bad%2").filePath == nil)
    }

    @Test func `changes apply in order, positions clamp, compiler columns convert`() {
        let document = TextDocument(
            uri: DocumentURI("file:///t"),
            languageID: "swift",
            version: 1,
            bytes: Array("ab\r\ncd😀e\n".utf8),
            encoding: .utf16
        )
        #expect(document.offset(of: Position(line: 1, character: 99)) == 11, "the end of the line, before its break")
        #expect(document.offset(of: Position(line: 9, character: 0)) == document.bytes.count)
        #expect(document.position(line: 2, utf8Column: 7) == Position(line: 1, character: 4))
        #expect(document.position(line: 3, utf8Column: 1) == Position(line: 2, character: 0))
        #expect(document.position(line: 4, utf8Column: 1) == nil)
        let changed = document.applying(
            [
                TextDocumentContentChangeEvent(range: Range(at: Position(line: 0, character: 1)), text: "X"),
                TextDocumentContentChangeEvent(
                    range: Range(start: Position(line: 1, character: 2), end: Position(line: 1, character: 4)),
                    text: ""
                )
            ],
            version: 2
        )
        #expect(changed.text == "aXb\r\ncde\n" && changed.version == 2)
        #expect(document.applying([TextDocumentContentChangeEvent(text: "new")], version: 3).text == "new")
    }

    @Test func `a document's handler runs once at a time, and skips to the latest`() async {
        let calls = Mutex<[Int]>([])
        let gate = AsyncStream<Void>.makeStream()
        let events = DocumentEvents { event in
            guard case .changed(let document) = event else { return }
            calls.withLock { $0.append(document.version) }
            if document.version == 1 { for await _ in gate.stream { break } }
        }
        let uri = DocumentURI("file:///t")
        for version in 1 ... 10 {
            events.submit(
                .changed(TextDocument(uri: uri, languageID: "", version: version, bytes: [], encoding: .utf8)),
                for: uri
            )
        }
        gate.continuation.yield()
        await events.idle()
        #expect(calls.withLock { $0 } == [1, 10])
    }
}
