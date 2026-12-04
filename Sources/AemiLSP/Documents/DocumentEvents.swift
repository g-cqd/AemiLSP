internal import Synchronization

/// Runs a service's document handlers one document at a time and in order, without holding up the reader: while a handler
/// runs for a document, only the latest event for it waits, the ones in between are skipped. A document that changes on
/// every keystroke is analysed once per pause, not once per key.
final class DocumentEvents: Sendable {
    enum Event: Sendable {
        case changed(TextDocument)
        case closed(DocumentURI)
    }

    typealias Handler = @Sendable (Event) async -> Void

    private struct State {
        /// Documents with a handler running, and the event waiting for each, if any.
        var running: [DocumentURI: Event?] = [:]
        var drains: [Int: Task<Void, Never>] = [:]
        var nextDrain = 0
    }

    private let state = Mutex(State())
    private let handler: Handler

    init(handler: @escaping Handler) { self.handler = handler }

    /// Hands `event` for `uri` to the handler, now or after the one running for `uri`.
    func submit(_ event: Event, for uri: DocumentURI) {
        state.withLock { state in
            if state.running[uri] != nil {
                state.running[uri] = .some(event)
                return
            }
            state.running[uri] = .some(nil)
            let key = state.nextDrain
            state.nextDrain += 1
            state.drains[key] = Task { [self] in
                await drain(uri, first: event)
                _ = self.state.withLock { $0.drains.removeValue(forKey: key) }
            }
        }
    }

    /// Returns once no handler runs or waits: what the server waits for before it says it has shut down.
    func idle() async {
        while let drain = state.withLock({ $0.drains.values.first }) { await drain.value }
    }

    private func drain(_ uri: DocumentURI, first: Event) async {
        var next: Event? = first
        while let event = next {
            await handler(event)
            next = state.withLock { state in
                guard case .some(.some(let waiting)) = state.running[uri] else {
                    state.running[uri] = nil
                    return nil
                }
                state.running[uri] = .some(nil)
                return waiting
            }
        }
    }
}
