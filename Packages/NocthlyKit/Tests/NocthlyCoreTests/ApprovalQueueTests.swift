import Foundation
import Testing
@testable import NocthlyCore

@Suite("Approval queue")
struct ApprovalQueueTests {
    let request = ApprovalRequest(
        tool: ToolDescriptor(name: "x_send", title: "Send", description: "", inputSchema: [:], access: .write),
        call: ToolCall(id: "1", name: "x_send", arguments: [:]), destination: "X"
    )

    @Test func answersReachTheWaiter() async {
        let queue = ApprovalQueue()
        async let decision = queue.decide(request)
        for await pending in queue.pending() where !pending.isEmpty {
            queue.resolve(id: pending[0].id, with: .allowOnce)
            break
        }
        #expect(await decision == .allowOnce)
    }

    @Test func timeoutDenies() async {
        #expect(await ApprovalQueue(timeout: .milliseconds(20)).decide(request) == .deny)
    }

    @Test func cancellationDenies() async {
        let queue = ApprovalQueue()
        let task = Task { await queue.decide(request) }
        for await pending in queue.pending() where !pending.isEmpty { break }
        task.cancel()
        #expect(await task.value == .deny)
        var remaining = queue.pending().makeAsyncIterator()
        #expect(await remaining.next()?.isEmpty == true)
    }
}
