import Common
import Foundation
import os

extension Thread {
    @discardableResult
    func runInLoopAsync(
        job: RunLoopJob,
        autoCheckCancelled: Bool = true,
        _ body: @Sendable @escaping (RunLoopJob) -> (),
    ) -> RunLoopJob {
        let action = RunLoopAction(job: job, autoCheckCancelled: autoCheckCancelled, body)
        // Alternative: CFRunLoopPerformBlock + CFRunLoopWakeUp
        action.perform(#selector(action.action), on: self, with: nil, waitUntilDone: false)
        return job
    }

    func runInLoop<T>(
        _ cm: CancellationMode,
        _ body: @Sendable @escaping (RunLoopJob) throws -> T,
    ) async throws -> T { // todo try to convert to typed throws
        try checkCancellation(cm)
        let job = RunLoopJob(cm)
        let oneShot = OneShotContinuation<T>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                oneShot.arm(cont)
                // It's unsafe to implicitly cancel because the continuation should be resumed exactly once
                self.runInLoopAsync(job: job, autoCheckCancelled: false) { job in
                    do {
                        try job.checkCancellation()
                        let value = try body(job)
                        oneShot.take()?.resume(returning: value)
                    } catch {
                        if cm == .nonCancellable { die() }
                        oneShot.take()?.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            job.cancel()
            // Don't wait for the thread. It may be blocked by an AX request to an unresponsive app
            if cm == .cancellable { oneShot.cancel() }
        }
    }
}

/// Makes sure that the continuation is resumed exactly once: either by the job or by the cancellation, whichever is first
private final class OneShotContinuation<T>: Sendable {
    private enum State {
        case notArmed
        case armed(CheckedContinuation<T, any Error>)
        case done
    }

    private let state = OSAllocatedUnfairLock<State>(initialState: .notArmed)

    func arm(_ cont: CheckedContinuation<T, any Error>) {
        let isCancelledAlready = state.withLock { state in
            if case .done = state { return true }
            state = .armed(cont)
            return false
        }
        if isCancelledAlready { cont.resume(throwing: CancellationError()) }
    }

    func take() -> CheckedContinuation<T, any Error>? {
        state.withLock { state in
            defer { state = .done }
            return if case .armed(let cont) = state { cont } else { nil }
        }
    }

    func cancel() { take()?.resume(throwing: CancellationError()) }
}

private final class RunLoopAction: NSObject, Sendable {
    private let _action: @Sendable (RunLoopJob) -> ()
    let job: RunLoopJob
    private let autoCheckCancelled: Bool
    private let _refreshSessionEvent: RefreshSessionEvent?
    init(job: RunLoopJob, autoCheckCancelled: Bool, _ action: @escaping @Sendable (RunLoopJob) -> ()) {
        self.job = job
        self.autoCheckCancelled = autoCheckCancelled
        _action = action
        _refreshSessionEvent = refreshSessionEvent
    }
    @objc func action() {
        if autoCheckCancelled && job.isCancelled { return }
        $refreshSessionEvent.withValue(_refreshSessionEvent) {
            _action(job)
        }
    }
}

final class RunLoopJob: Sendable, AeroAny {
    // Alternative 1. In #macos15, it's possible to use `Atomic<Bool>` from `Synchronization` module
    // Alternative 2. https://github.com/apple/swift-atomics/tree/main but I don't want to add one more dependency just for
    //                AtomicBool
    nonisolated(unsafe) private var _isCancelled: Int32 = 0
    var isCancelled: Bool { unsafe _isCancelled == 1 }
    func cancel() {
        if cm == .nonCancellable { return }
        while !isCancelled {
            unsafe OSAtomicCompareAndSwapInt(0, 1, &_isCancelled)
        }
    }

    let cm: CancellationMode
    public init(_ cm: CancellationMode) { self.cm = cm }

    static let cancelled: RunLoopJob = RunLoopJob(.cancellable).also { $0.cancel() }

    func checkCancellation() throws {
        if cm == .cancellable && isCancelled {
            throw CancellationError()
        }
    }
}
