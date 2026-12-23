import Common

/// Returns nil if the body doesn't finish in time. The body must support cancellation
@MainActor func withDeadline<T>(_ deadline: Duration, _ body: @escaping @Sendable @MainActor () async throws -> T) async throws -> T? {
    try await withThrowingTaskGroup(of: MainActorRef<T>?.self) { group in
        defer { group.cancelAll() }
        group.addTask { @Sendable @MainActor in MainActorRef(try await body()) }
        group.addTask { @Sendable @MainActor in
            try await Task.sleep(for: deadline)
            return nil
        }
        return try await group.next()??.value
    }
}
