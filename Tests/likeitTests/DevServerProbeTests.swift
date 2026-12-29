import Network
import Testing
@testable import likeit

/// What tells a board's "Not running" from a page that is only slow.
@MainActor struct DevServerProbeTests {
    @Test func aListenerCountsAndAClosedPortDoesNot() async throws {
        let listener = try NWListener(using: .tcp)
        listener.newConnectionHandler = { $0.cancel() }
        let ports = AsyncStream<UInt16> { answers in
            listener.stateUpdateHandler = { [weak listener] state in
                guard case .ready = state, let port = listener?.port else { return }
                answers.yield(port.rawValue)
                answers.finish()
            }
        }
        listener.start(queue: .global())
        var port: UInt16 = 0
        for await ready in ports { port = ready }
        // It never answers a request: a busy dev server is still there.
        #expect(await CanvasController.isListening(at: "http://localhost:\(port)/page"))
        listener.cancel()
        try await Task.sleep(for: .milliseconds(200))
        #expect(!(await CanvasController.isListening(at: "http://localhost:\(port)/page")))
    }
}
