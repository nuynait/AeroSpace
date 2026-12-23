@testable import AppBundle
import Common
import Foundation
import Testing

@MainActor
@Suite(.serializedGlobally)
struct RunLoopTest {
    @Test func testRunInLoopReturnsValue() async throws {
        let thread = startRunLoopThread()
        assertEquals(try await thread.runInLoop(.cancellable) { _ in 42 }, 42)
        stop(thread)
    }

    @Test func testCancellationDoesNotWaitForBlockedThread() async throws {
        let thread = startRunLoopThread()
        let unblock = DispatchSemaphore(value: 0)
        thread.runInLoopAsync(job: RunLoopJob(.cancellable)) { _ in unblock.wait() } // Unresponsive app

        let task = Task.startUnstructured { _ = try await thread.runInLoop(.cancellable) { _ in 42 } }
        try await Task.sleep(for: .milliseconds(50))
        let start = ContinuousClock.now
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(ContinuousClock.now - start < .seconds(2))

        unblock.signal()
        // The cancelled job must not resume the continuation for the second time, and the thread must stay usable
        assertEquals(try await thread.runInLoop(.cancellable) { _ in 43 }, 43)
        stop(thread)
    }

    @Test func testDeadline() async throws {
        let thread = startRunLoopThread()
        assertEquals(try await withDeadline(.seconds(5)) { try await thread.runInLoop(.cancellable) { _ in 42 } }, 42)

        let unblock = DispatchSemaphore(value: 0)
        thread.runInLoopAsync(job: RunLoopJob(.cancellable)) { _ in unblock.wait() } // Unresponsive app
        assertNil(try await withDeadline(.milliseconds(50)) { try await thread.runInLoop(.cancellable) { _ in 42 } })
        unblock.signal()
        stop(thread)
    }
}

private func startRunLoopThread() -> Thread {
    let thread = Thread {
        RunLoop.current.add(Port(), forMode: .default) // Otherwise, the run loop exits immediately
        CFRunLoopRun()
    }
    thread.start()
    return thread
}

private func stop(_ thread: Thread) {
    thread.runInLoopAsync(job: RunLoopJob(.nonCancellable)) { _ in CFRunLoopStop(CFRunLoopGetCurrent()) }
}
