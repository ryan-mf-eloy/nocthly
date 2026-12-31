struct CLITimeout: Error, Hashable {}

/// Runs `body`, cancelling it and throwing `CLITimeout` when it takes longer than `limit`.
func withCLITimeout<Value: Sendable>(
    _ limit: Duration, _ body: @escaping @Sendable () async throws -> Value
) async throws -> Value {
    try await withThrowingTaskGroup(of: Value?.self) { group in
        group.addTask { try await body() }
        group.addTask {
            try await Task.sleep(for: limit)
            return nil
        }
        defer { group.cancelAll() }
        guard let first = try await group.next(), let value = first else { throw CLITimeout() }
        return value
    }
}
