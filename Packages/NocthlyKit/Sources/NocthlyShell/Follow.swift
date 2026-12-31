import Observation

/// Runs `action` with the value now and each time it is another one. `Observations` by itself also repeats the value
/// when something else of what it read was written, and the whole state of the notch is one property.
public func follow<Value: Equatable & Sendable>(
    _ value: @escaping @MainActor @Sendable () -> Value, _ action: @escaping @MainActor (Value) -> Void
) -> Task<Void, Never> {
    Task {
        var last: Value?
        // Swift 6.3 builds a closure that crashes when `@MainActor` is written here. It is on the main actor either way.
        for await value in Observations({ value() }) where value != last {
            last = value
            action(value)
        }
    }
}
