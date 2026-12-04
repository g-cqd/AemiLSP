internal import Synchronization

/// The open documents, changed on the connection's reader in the order the client's notifications arrive, and read from
/// anywhere.
final class DocumentStore: Sendable {
    private struct State {
        var documents: [DocumentURI: TextDocument] = [:]
        /// When each was opened, in openings: the first to close when there is no more room.
        var openings: [DocumentURI: Int] = [:]
        var nextOpening = 0
    }

    private let state = Mutex(State())
    /// The most documents kept open: a client that opens more without closing any loses the least recently opened.
    let capacity: Int

    init(capacity: Int) { self.capacity = max(1, capacity) }

    var all: [DocumentURI: TextDocument] { state.withLock { $0.documents } }

    func document(_ uri: DocumentURI) -> TextDocument? { state.withLock { $0.documents[uri] } }

    /// Opens `document`; returns the URI of a document closed to make room for it.
    func open(_ document: TextDocument) -> DocumentURI? {
        state.withLock { state in
            var evicted: DocumentURI?
            if state.documents[document.uri] == nil, state.documents.count >= capacity,
                let oldest = state.openings.min(by: { $0.value < $1.value })?.key
            {
                state.documents[oldest] = nil
                state.openings[oldest] = nil
                evicted = oldest
            }
            state.documents[document.uri] = document
            state.openings[document.uri] = state.nextOpening
            state.nextOpening += 1
            return evicted
        }
    }

    /// The document after `changes`, or nil when it is not open.
    func change(_ uri: DocumentURI, version: Int, _ changes: [TextDocumentContentChangeEvent]) -> TextDocument? {
        state.withLock { state in
            guard let document = state.documents[uri] else { return nil }
            let changed = document.applying(changes, version: version)
            state.documents[uri] = changed
            return changed
        }
    }

    func close(_ uri: DocumentURI) {
        state.withLock { state in
            state.documents[uri] = nil
            state.openings[uri] = nil
        }
    }
}
