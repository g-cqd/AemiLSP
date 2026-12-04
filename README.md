# AemiLSP

The Language Server Protocol for Swift 6 tools, without Foundation: a tool provides what it knows about a document, and
`LanguageServer` does the protocol around it. Built on `AemiJSONRPC` (framing, connection, cancellation) and `AemiText`
(positions in UTF-8, UTF-16 and UTF-32).

```swift
import AemiLSP

struct Checker: LanguageService {
    var capabilities: [String: JSONValue] { ["codeActionProvider": true] }

    func documentChanged(_ document: TextDocument, client: LanguageClient) async {
        let diagnostics = findings(in: document.bytes).compactMap { finding in
            document.position(line: finding.line, utf8Column: finding.column).map {
                Diagnostic(range: Range(at: $0), severity: .warning, source: "checker", message: finding.message)
            }
        }
        await client.publishDiagnostics(diagnostics, for: document.uri, version: document.version)
    }
}

let code = await LanguageServer(name: "checker", version: "1.0", service: Checker()).runStandardStreams()
```

What `LanguageServer` does:

- **Lifecycle**: `initialize`, `initialized`, `shutdown`, `exit`; requests before `initialize` get `ServerNotInitialized`,
  requests after `shutdown` are invalid, and the exit code is 0 only after `shutdown`.
- **Position encoding**: UTF-8 when the client offers it, else UTF-16. `TextDocument` converts between positions, byte
  offsets, and the 1-based line and UTF-8 column compilers report.
- **Documents**: open, incremental and full changes, save, close; a request sees the documents as they were when it
  arrived. The service hears of one document's changes in order, and of only the latest when it is slower than the
  client types.
- **Concurrency and cancellation**: requests run concurrently; `$/cancelRequest` cancels one and answers it
  `RequestCancelled`.
- **Bounds**: 8 KiB of headers and 64 MiB a message; at most 1,024 open documents, the oldest closed past that.

## Requirements

- Swift 6.4+ (Swift 6 language mode)
- macOS 15+, iOS 18+, tvOS 18+, watchOS 11+, visionOS 2+, or Linux

## Installation

```swift
dependencies: [
    .package(url: "https://github.com/g-cqd/AemiLSP.git", branch: "main")
]
```

## Documentation

- [Contributing](CONTRIBUTING.md)
- [Security](SECURITY.md)

## License

MIT. See [LICENSE](LICENSE).
